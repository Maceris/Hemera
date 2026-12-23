#include "middle_end/generate.h"
#include "middle_end/code_values.h"
#include "back_end/threaded_dispatch.h"
#include "util/phase_timer.h"

#include <algorithm>
#include <array>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <format>
#include <functional>
#include <map>
#include <set>
#include <string>
#include <vector>

#include "error/reporting.h"
#include "front_end/checking.h"
#include "front_end/documentation.h"
#include "front_end/front_end.h"
#include "front_end/walk.h"
#include "lexer/identifiers.h"
#include "lexer/lexer.h"
#include "parser/parser.h"
#include "hmir/hmir_dialect.h"
#include "hmir/hmir_ops.h"
#include "hmir/hmir_passes.h"

#include "llvm/ADT/APFloat.h"
#include "llvm/BinaryFormat/Dwarf.h"
#include "llvm/IR/IRBuilder.h"
#include "llvm/IR/Module.h"
#include "llvm/MC/MCSubtargetInfo.h"
#include "llvm/MC/TargetRegistry.h"
#include "llvm/Support/TargetSelect.h"
#include "llvm/TargetParser/Host.h"
#include "llvm/TargetParser/RISCVISAInfo.h"
#include "llvm/TargetParser/Triple.h"
#include "mlir/Dialect/LLVMIR/LLVMDialect.h"
#include "mlir/Dialect/LLVMIR/LLVMTypes.h"
#include "mlir/IR/Builders.h"
#include "mlir/IR/BuiltinAttributes.h"
#include "mlir/IR/BuiltinDialect.h"
#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/IR/BuiltinTypes.h"
#include "mlir/IR/IRMapping.h"
#include "mlir/IR/Verifier.h"
#include "mlir/Interfaces/SideEffectInterfaces.h"
#include "mlir/Pass/PassManager.h"
#include "mlir/Target/LLVMIR/Dialect/Builtin/BuiltinToLLVMIRTranslation.h"
#include "mlir/Target/LLVMIR/Dialect/LLVMIR/LLVMToLLVMIRTranslation.h"
#include "mlir/Target/LLVMIR/Export.h"
#include "middle_end/jit.h"
#include "middle_end/reflection.h"
#include "middle_end/schema_writer.h"
#include "middle_end/build.h"
#include "middle_end/build_cache.h"

namespace hemera {

	namespace LLVM = mlir::LLVM;

	/*
	 * Code generation, from what the checker recorded of each body (CheckedBody). Every Hemera
	 * value is an LLVM value laid out like its type (docs/types.md, Memory Layout): structs are
	 * packed LLVM structs with their padding as bytes, so offsets match. Every local lives in a
	 * stack slot, which LLVM promotes to registers. Each function takes the context, a pointer,
	 * first. Control flow is HMIR's (scope, loop, if, defer, break, continue, return), lowered to
	 * branches once defers are expanded; a switch is a loop that runs once, so break leaves it.
	 */

	static std::string text_of(InternedString value) {
		return value != nullptr ? std::string(std::string_view(*value)) : std::string();
	}

	static bool is_text(InternedString value, std::string_view text) {
		return value != nullptr && std::string_view(*value) == text;
	}

	static bool is_assign(const ast::Node* node) {
		return TokenType::OPERATOR_ASSIGN == node->value.type;
	}

	/// <summary>
	/// What an expression gave: a value, or a location (where a value is, which value is loaded
	/// from when it's needed), or something that isn't a value, like a type or a package.
	/// </summary>
	struct Emitted {
		ValueKind kind = ValueKind::NOTHING;
		mlir::Value value;
		mlir::Value address;
		TypeInfo* type = nullptr;
		/// <summary>
		/// A call's several results: value is a struct of them.
		/// </summary>
		std::vector<TypeInfo*> results;
		/// <summary>
		/// For a VARIANT, which one; for a BUILTIN_FUNCTION, its name.
		/// </summary>
		size_t variant = 0;
		InternedString name = nullptr;
		/// <summary>
		/// For a typed constant in another constant's value, which can't load from its global:
		/// the constant, whose value is generated again where it's needed.
		/// </summary>
		Declaration* constant = nullptr;
		/// <summary>
		/// A call to a function that never returns.
		/// </summary>
		bool never_returns = false;
		/// <summary>
		/// For a relative pointer's place, the relative pointer stored at address, which reads as type, the pointer it
		/// holds (docs/types.md, Relative Pointers). & and assignment use the place itself.
		/// </summary>
		TypeInfo* relative = nullptr;
		/// <summary>
		/// For a swizzle of several elements read from a place, like v.zx (docs/types.md, Arrays as Vectors): the array
		/// it's of, and which elements, in order, so an assignment can store through it. The Emitted itself is a copy.
		/// </summary>
		mlir::Value swizzle_base;
		std::vector<int64_t> swizzle;
	};

	struct Breakable {
		/// <summary>
		/// A loop, which continue goes to, rather than a switch, which only break leaves. Both
		/// are hmir.loop, so break and continue count both.
		/// </summary>
		bool continues;
		/// <summary>
		/// A compute block's, also an hmir.loop, which give leaves, and break and continue pass through on their
		/// way to a loop or switch: where its value goes, and its type (docs/control_flow.md, Compute Blocks).
		/// </summary>
		bool computes = false;
		mlir::Value slot = mlir::Value();
		TypeInfo* type = nullptr;
	};

	struct FunctionState {
		Declaration* declaration = nullptr;
		/// <summary>
		/// It has a DISubprogram, so each statement sets the location of what it generates.
		/// </summary>
		bool debug_info = false;
		/// <summary>
		/// With debug_info, the DISubprogram its locals are scoped to, and its symbol, which the debug table names it by.
		/// </summary>
		LLVM::DISubprogramAttr subprogram;
		std::string symbol;
		CheckedBody* checked = nullptr;
		TypeInfoFunction const* type = nullptr;
		/// <summary>
		/// Each local's slot, by its key (where it's defined).
		/// </summary>
		std::map<const void*, mlir::Value> slots;
		/// <summary>
		/// Locals kept as values rather than in slots: scalars nothing assigns to or takes the address of
		/// (in_slot), by their key. LLVM would take them out of memory anyway; this way it starts with less.
		/// </summary>
		std::map<const void*, mlir::Value> values;
		/// <summary>
		/// The locals that need a slot: assigned to, or with their address taken, by their key.
		/// </summary>
		std::set<const void*> in_slot;
		/// <summary>
		/// Constants defined in the body, like c :: 3, by their key: their value's expression.
		/// </summary>
		std::map<const void*, ast::Node*> constants;
		/// <summary>
		/// The current context, a pointer to a runtime.Context.
		/// </summary>
		mlir::Value context;
		/// <summary>
		/// Where the result goes, for a function whose result is too large for registers (result_through_pointer).
		/// </summary>
		mlir::Value result_pointer;
		std::vector<Breakable> breakables;
		/// <summary>
		/// Where stack slots are made: the function's first block. Null for a constant's
		/// initializer, which can't have any.
		/// </summary>
		mlir::Block* entry = nullptr;
		/// <summary>
		/// The struct field whose default is being generated, in a function that makes the struct or another constant:
		/// what it points to can't be in the function's frame, which the struct may outlive (constant_copy). Null for
		/// anything else.
		/// </summary>
		const StructMember* field_default = nullptr;
	};

	struct Generator {
		ProgramInfo* program;
		NameRegistry& names;
		mlir::MLIRContext* context;
		mlir::ModuleOp module;
		mlir::OpBuilder builder;
		mlir::Location loc;
		std::map<const TypeInfo*, mlir::Type> types;
		/// <summary>
		/// For each struct, which LLVM element each member is (padding is elements too), or -1
		/// for a #union struct's members, which share its bytes.
		/// </summary>
		std::map<const TypeInfoStruct*, std::vector<int64_t>> member_elements;
		std::map<Declaration*, LLVM::LLVMFuncOp> functions;
		std::map<Declaration*, LLVM::GlobalOp> globals;
		std::set<std::string> symbols;
		std::vector<Declaration*> pending;
		std::map<std::string, LLVM::GlobalOp> strings;
		/// Each source location passed by pointer (location_address), by its file, function, line and column.
		std::map<std::tuple<std::string, std::string, uint32_t, uint32_t>, LLVM::GlobalOp> locations;
		/// <summary>
		/// Each type's descriptor, the base/compiler TypeInfo a type value points to.
		/// </summary>
		std::map<const TypeInfo*, LLVM::GlobalOp> descriptors;
		/// <summary>
		/// Each entry function's body, which its generated code calls (docs/calling_convention.md, Entry Functions).
		/// </summary>
		std::map<Declaration*, LLVM::LLVMFuncOp> entry_bodies;
		/// <summary>
		/// Each #foreign function with a struct by value's shim, called as C calls the function: what its value is.
		/// What functions holds is what Hemera code calls by name, which lowers the structs first.
		/// </summary>
		std::map<Declaration*, LLVM::LLVMFuncOp> foreign_by_value_shims;
		/// <summary>
		/// What lowers the structs of a call through a function value of C's convention, by the function's type.
		/// </summary>
		std::map<TypeInfo const*, LLVM::LLVMFuncOp> by_value_calls;
		/// <summary>
		/// The table x86_64.entry_points made for each entry function, by its symbol.
		/// </summary>
		std::map<std::string, LLVM::GlobalOp> entry_tables;
		/// <summary>
		/// The module's assembly: entry functions' code, their stubs, and return_to_user.
		/// </summary>
		std::vector<std::string> module_assembly;
		/// <summary>
		/// The libraries #foreign functions the program calls come from, for the linker.
		/// </summary>
		std::set<std::string> libraries;
		/// <summary>
		/// A hosted Linux program that declares #foreign functions of its own, so it links the C
		/// library: it starts through libc's __libc_start_main, and the runtime makes its threads with
		/// pthreads, since C needs its own state set up on every thread that calls it
		/// (docs/compilation.md, Linking C on Linux). base's own #foreign functions don't count.
		/// </summary>
		bool c_library = false;
		/// <summary>
		/// Generating compile-time code (docs/compilation.md, Compile-Time Execution), for #is_compile_time.
		/// </summary>
		bool compile_time = false;
		/// <summary>
		/// For compile-time code, the operating system of the program being compiled, which base's code
		/// is chosen for, while the code runs on the host's (options->os).
		/// </summary>
		OSType target_os = OSType::UnknownOS;
		/// <summary>
		/// For compile-time code, the options of the program being compiled, which compiler.current_build_options and
		/// the other questions about the program answer from, while the code is compiled with the host's (options).
		/// Null otherwise.
		/// </summary>
		const Options* program_options = nullptr;
		/// <summary>
		/// Which x86 extensions the target has, by LLVM's name, as they're asked about (x86_has).
		/// </summary>
		std::map<std::string, bool, std::less<>> x86_features;
		/// <summary>
		/// What compile-time code gave, by the constant's declaration or the #run's node, so each runs once.
		/// </summary>
		std::map<const void*, CompileTimeValue> compile_time_values;
		size_t compile_time_globals = 0;
		/// <summary>
		/// Generating compile-time code while the program is still being checked: functions and constants
		/// it reaches that aren't checked yet are listed in unchecked instead of reported, and errors are held
		/// back, since the code is generated again once they are.
		/// </summary>
		bool collecting = false;
		std::vector<Declaration*> unchecked;
		/// <summary>
		/// In compile-time code, what it refers to that's in the compiler: type descriptors (middle_end/reflection.h).
		/// </summary>
		std::vector<std::pair<std::string, const void*>> compile_time_symbols;
		/// <summary>
		/// In compile-time code, the program's library of what earlier runs compiled, and what this run defines
		/// for later ones and calls from earlier ones (middle_end/jit.h).
		/// </summary>
		CompileTimeLinks links;
		/// <summary>
		/// The file errors are in when there's no declaration being generated, like a top-level #run's.
		/// </summary>
		std::string file_path;
		struct HeldError {
			std::string file_path;
			uint32_t line;
			uint16_t column;
			std::string what;
		};
		std::vector<HeldError> held;
		/// <summary>
		/// How many arrays descriptors have used, like an enum's members, for their globals' names.
		/// </summary>
		size_t type_data = 0;
		/// <summary>
		/// Constants whose value is being generated, so one inlined into another can't loop.
		/// </summary>
		std::set<Declaration*> inlining;
		/// <summary>
		/// What the left of |> gave, for the call on its right.
		/// </summary>
		std::vector<Emitted> piped;
		FunctionState* state = nullptr;
		const Options* options = nullptr;
		InternedString input_package = nullptr;
		/// <summary>
		/// Globals the linker must keep though nothing refers to them: #externally_initialized ones.
		/// </summary>
		std::vector<LLVM::GlobalOp> used;
		bool failed = false;
		/// <summary>
		/// Debug info (Options::debug_info): the program's compile unit, made with its first function,
		/// and each source file's.
		/// </summary>
		LLVM::DICompileUnitAttr compile_unit;
		std::map<std::string, LLVM::DIFileAttr> debug_files;
		/// <summary>
		/// Each type's DWARF description, made once (debug_type), and a struct's or union's declaration alone, which
		/// pointers to it refer to, so no description refers back to itself.
		/// </summary>
		std::map<TypeInfo const*, LLVM::DITypeAttr> debug_types;
		std::map<TypeInfo const*, LLVM::DITypeAttr> debug_declarations;
		/// <summary>
		/// Each local described to the debugger, in the order they're generated: its function's symbol, its name, its
		/// line, its argument number (0 for a local that isn't a parameter) and its type, for the debug table.
		/// </summary>
		struct DebugVariable {
			std::string function;
			std::string name;
			unsigned line = 0;
			unsigned arg = 0;
			TypeInfo const* type = nullptr;
		};
		std::vector<DebugVariable> debug_variables;
		/// <summary>
		/// The functions with debug info and their names, for intrinsics.function_names' table, and
		/// that table's view once the program asks for it.
		/// </summary>
		std::vector<std::pair<LLVM::LLVMFuncOp, std::string>> named_functions;
		LLVM::GlobalOp function_names;
		TypeInfo* function_names_type = nullptr;
		/// <summary>
		/// Typed libraries (docs/compilation.md, Typed Libraries): each export of a library the program calls, with
		/// the slot its calls go through and the library's file, and intrinsics.library_imports' table once the
		/// runtime asks for it.
		/// </summary>
		struct LinkedImport {
			Declaration* declaration = nullptr;
			LLVM::GlobalOp slot;
			std::string library;
		};
		std::vector<LinkedImport> linked_imports;
		LLVM::GlobalOp library_imports;
		TypeInfo* library_imports_type = nullptr;

		Generator(ProgramInfo* program_, mlir::ModuleOp module_)
			: program{ program_ }
			, names{ program_->names }
			, context{ module_.getContext() }
			, module{ module_ }
			, builder{ module_.getContext() }
			, loc{ builder.getUnknownLoc() }
		{}
	};

	static std::string current_file(Generator& generator) {
		Declaration* declaration = generator.state != nullptr ? generator.state->declaration : nullptr;
		return declaration != nullptr ? file_path_of(declaration->package_path, declaration->file_name) : generator.file_path;
	}

	/*
	 * #package_name: the name the package of the code being generated gives itself, in its package statement. Code in a
	 * declaration is in the declaration's package; top-level code, like a #run, is in its file's.
	 */
	static std::string current_package_name(Generator& generator) {
		if (generator.program == nullptr) {
			return std::string();
		}
		Declaration* declaration = generator.state != nullptr ? generator.state->declaration : nullptr;
		const PackageInfo* found = nullptr;
		if (declaration != nullptr) {
			auto package = generator.program->packages.find(declaration->package_path);
			found = package != generator.program->packages.end() ? package->second : nullptr;
		}
		else {
			for (const auto& [package_path, package] : generator.program->packages) {
				for (const auto& [file_name, file] : package->files) {
					if (file_path_of(package_path, file_name) == generator.file_path) {
						found = package;
					}
				}
			}
		}
		return found != nullptr && found->self_reported_name != nullptr ? std::string(*found->self_reported_name) : std::string();
	}

	/*
	 * A source file as what the program says about it names it (docs/compilation.md, Deterministic Output): the same
	 * wherever the sources are. base's are <base>/..., std's <std>/..., and anything else relative to the folder of the
	 * package being built, with / throughout. Error messages keep the path on disk.
	 */
	static std::string source_name(Generator& generator, const std::string& path) {
		std::filesystem::path file(path);
		if (!file.is_absolute() || generator.options == nullptr) {
			std::string kept = path;
			std::replace(kept.begin(), kept.end(), '\\', '/');
			return kept;
		}
		file = file.lexically_normal();
		const auto beneath = [&](const std::filesystem::path& folder) -> std::optional<std::string> {
			if (folder.empty()) {
				return std::nullopt;
			}
			const std::filesystem::path relative = file.lexically_relative(std::filesystem::absolute(folder).lexically_normal());
			if (relative.empty() || *relative.begin() == "..") {
				return std::nullopt;
			}
			return relative.generic_string();
		};
		auto std_folder = generator.options->builtin_paths.find(BuiltinPackage::STD);
		if (std_folder != generator.options->builtin_paths.end()) {
			if (std::optional<std::string> inside = beneath(std_folder->second)) {
				return "<std>/" + *inside;
			}
		}
		std::filesystem::path root = std::filesystem::absolute(generator.options->input).lexically_normal();
		if (!std::filesystem::is_directory(root)) {
			root = root.parent_path();
		}
		const std::filesystem::path relative = file.lexically_relative(root);
		return relative.empty() ? file.filename().generic_string() : relative.generic_string();
	}

	// Reports what code generation can't do yet; the caller carries on with a placeholder.
	// What can't be generated yet, at node in file.
	static void unsupported_in(Generator& generator, const std::string& file, const ast::Node* node, std::string what) {
		generator.failed = true;
		if (generator.collecting) {
			generator.held.push_back({ file, node != nullptr ? node->value.line_number : 0,
				node != nullptr ? node->value.column_number : uint16_t(0), std::move(what) });
			return;
		}
		report_error(ErrorCode::E5002, file, node != nullptr ? node->value.line_number : 0,
			node != nullptr ? node->value.column_number : 0, std::move(what));
	}

	// What can't be generated yet, at node in the file being generated.
	static void unsupported(Generator& generator, const ast::Node* node, std::string what) {
		unsupported_in(generator, current_file(generator), node, std::move(what));
	}

	// ---------------------------------------------------------------------------------------------
	// Types

	static TypeInfo const* base(TypeInfo const* type) {
		return type != nullptr ? get_base_type(type) : nullptr;
	}

	static bool is_variant(TypeInfo const* type, TypeInfoVariant variant) {
		type = base(type);
		return type != nullptr && variant == type->variant;
	}

	static bool is_signed(TypeInfo const* type) {
		type = base(type);
		if (type != nullptr && TypeInfoVariant::ENUM == type->variant) {
			type = base(static_cast<TypeInfoEnum const*>(type)->backing_type);
		}
		return type != nullptr && TypeInfoVariant::INTEGER == type->variant
			&& static_cast<TypeInfoInteger const*>(type)->is_signed;
	}

	static bool is_float(TypeInfo const* type) {
		return is_variant(type, TypeInfoVariant::FLOAT);
	}

	// A complex number or a quaternion, an array of its float parts (TypeInfoComposite).
	static bool is_composite(TypeInfo const* type) {
		return is_variant(type, TypeInfoVariant::COMPLEX) || is_variant(type, TypeInfoVariant::QUATERNION);
	}

	static bool is_raw_string(TypeInfo const* type) {
		return is_variant(type, TypeInfoVariant::STRING) && static_cast<TypeInfoString const*>(base(type))->is_raw;
	}

	static mlir::Type pointer_type(Generator& generator) {
		return LLVM::LLVMPointerType::get(generator.context);
	}

	static mlir::Type integer_type(Generator& generator, size_t bytes) {
		return mlir::IntegerType::get(generator.context, static_cast<unsigned>(bytes * 8));
	}

	static mlir::Type usize_type(Generator& generator) {
		return integer_type(generator, POINTER_SIZE);
	}

	static mlir::Type llvm_type(Generator& generator, TypeInfo const* type);

	// A struct of the given element types, packed: its padding is explicit, to match our layout.
	static mlir::Type packed(Generator& generator, const std::vector<mlir::Type>& elements) {
		return LLVM::LLVMStructType::getLiteral(generator.context, elements, true);
	}

	static mlir::Type bytes_type(Generator& generator, size_t count) {
		return LLVM::LLVMArrayType::get(integer_type(generator, 1), count);
	}

	// A count and a pointer: a string, or a view of an array.
	static mlir::Type view_type(Generator& generator) {
		return packed(generator, { usize_type(generator), pointer_type(generator) });
	}

	/*
	 * The pieces a union's value of size bytes is carried in, as LLVM holds it, each an offset and a width in bytes: 8
	 * bytes each, end to end, a register's worth, and where fewer are left, the widest power of two that fits. Wider
	 * than the union's alignment is fine: only the value is in pieces, and memory is read and written as its layout says.
	 */
	static std::vector<std::pair<size_t, size_t>> piece_layout(size_t size) {
		std::vector<std::pair<size_t, size_t>> pieces;
		for (size_t at = 0; at < size;) {
			size_t width = 8;
			while (width > size - at) {
				width /= 2;
			}
			pieces.emplace_back(at, width);
			at += width;
		}
		return pieces;
	}

	// A struct's members at their offsets, with padding between them and at the end.
	static mlir::Type struct_type(Generator& generator, TypeInfoStruct const* type) {
		std::vector<mlir::Type> elements;
		std::vector<int64_t> indexes;
		if (type->is_union) {
			/*
			 * Its members overlap, so none has an element: its bytes as integer pieces (piece_layout), not an array of
			 * bytes, which LLVM copies a byte at a time
			 */
			for (const auto& [at, width] : piece_layout(type->size)) {
				elements.push_back(integer_type(generator, width));
			}
			indexes.assign(type->members.size(), -1);
		}
		else {
			size_t offset = 0;
			for (const StructMember& member : type->members) {
				if (member.offset > offset) {
					elements.push_back(bytes_type(generator, member.offset - offset));
				}
				indexes.push_back(static_cast<int64_t>(elements.size()));
				elements.push_back(llvm_type(generator, member.member_type));
				offset = member.offset + member.member_type->size;
			}
			if (type->size > offset) {
				elements.push_back(bytes_type(generator, type->size - offset));
			}
		}
		generator.member_elements[type] = indexes;
		return packed(generator, elements);
	}

	/*
	 * A tagged union's bytes as LLVM holds its value: pieces of 8 bytes, end to end (piece_layout), the tag in the first
	 * one's low bytes. Not a tag and an array of bytes, which LLVM splits into a value for each byte, so that a 16-byte
	 * Result went back through memory a byte at a time; two pieces fit two registers (docs/calling_convention.md, Large
	 * Values). A piece that each variant either leaves alone or fills with one pointer, or one float or integer as wide
	 * as the piece, is that type, so a Result[rawptr, E]'s pointer stays a pointer; any other piece is an integer. Its
	 * layout is the union's own (lay_out_union); this is only how its value is carried.
	 */
	static std::vector<mlir::Type> union_pieces(Generator& generator, TypeInfoUnion const* type) {
		std::vector<mlir::Type> pieces;
		for (const auto& [at, piece] : piece_layout(type->size)) {
			mlir::Type integer = integer_type(generator, piece);
			// The first piece holds the tag
			mlir::Type chosen = at == 0 ? integer : mlir::Type();
			bool mixed = at == 0;
			for (const UnionVariant& variant : type->variants) {
				for (size_t i = 0; i < variant.types.size() && i < variant.offsets.size() && !mixed; ++i) {
					const size_t start = variant.offsets[i];
					const size_t end = start + variant.types[i]->size;
					if (end <= at || start >= at + piece) {
						continue;
					}
					mlir::Type held = start == at && end == at + piece ? llvm_type(generator, variant.types[i]) : mlir::Type();
					const bool scalar = held && (mlir::isa<LLVM::LLVMPointerType>(held)
						|| ((mlir::isa<mlir::IntegerType>(held) || mlir::isa<mlir::FloatType>(held)) && held.getIntOrFloatBitWidth() == piece * 8));
					if (!scalar || (chosen && chosen != held)) {
						mixed = true;
					}
					chosen = held;
				}
			}
			pieces.push_back(mixed || !chosen ? integer : chosen);
		}
		return pieces;
	}

	/*
	 * A tagged union's value of only a tag, the rest zero, as union_pieces carries it: a constant, so it works in a
	 * global's initializer too.
	 */
	static mlir::Value union_of_tag(Generator& generator, TypeInfo const* type, int64_t tag);

	static mlir::Type llvm_type(Generator& generator, TypeInfo const* type) {
		if (type == nullptr) {
			return LLVM::LLVMVoidType::get(generator.context);
		}
		auto cached = generator.types.find(type);
		if (cached != generator.types.end()) {
			return cached->second;
		}
		mlir::Type result;
		const TypeInfoVariant variant = type->variant;
		if (TypeInfoVariant::ALIAS == variant) {
			result = llvm_type(generator, static_cast<TypeInfoAlias const*>(type)->base_type);
		}
		else if (TypeInfoVariant::INTEGER == variant || TypeInfoVariant::ENUM == variant
			|| TypeInfoVariant::CHAR == variant) {
			result = integer_type(generator, type->size);
		}
		else if (TypeInfoVariant::BOOLEAN == variant) {
			// bool is an i1, which takes a byte in memory; b16 to b64 are integers
			result = type->size == 1 ? mlir::IntegerType::get(generator.context, 1) : integer_type(generator, type->size);
		}
		else if (TypeInfoVariant::FLOAT == variant && native_of(const_cast<TypeInfo*>(type)) != type) {
			// An endian-specific float is its bytes, in its order, until it's read as its native type
			result = integer_type(generator, type->size);
		}
		else if (TypeInfoVariant::FLOAT == variant) {
			result = type->size == 2 ? static_cast<mlir::Type>(mlir::Float16Type::get(generator.context))
				: type->size == 4 ? static_cast<mlir::Type>(mlir::Float32Type::get(generator.context))
				: static_cast<mlir::Type>(mlir::Float64Type::get(generator.context));
		}
		else if (TypeInfoVariant::POINTER == variant) {
			auto pointer = static_cast<TypeInfoPointer const*>(type);
			result = pointer->is_relative ? integer_type(generator, pointer->size) : pointer_type(generator);
		}
		else if (TypeInfoVariant::FUNCTION == variant || TypeInfoVariant::TYPE == variant) {
			result = pointer_type(generator);
		}
		else if (TypeInfoVariant::STRING == variant) {
			result = static_cast<TypeInfoString const*>(type)->is_raw ? pointer_type(generator) : view_type(generator);
		}
		else if (TypeInfoVariant::ANY == variant) {
			result = packed(generator, { pointer_type(generator), pointer_type(generator) });
		}
		else if (TypeInfoVariant::ARRAY == variant) {
			auto array = static_cast<TypeInfoArray const*>(type);
			if (ArrayType::STATIC == array->array_type) {
				result = LLVM::LLVMArrayType::get(llvm_type(generator, array->element_type), array->count);
			}
			else if (ArrayType::VIEW == array->array_type) {
				result = view_type(generator);
			}
			else {
				// count, data, capacity, and the allocator's function and data
				result = packed(generator, { usize_type(generator), pointer_type(generator), usize_type(generator),
					pointer_type(generator), pointer_type(generator) });
			}
		}
		else if (TypeInfoVariant::MATRIX == variant) {
			// Its elements, column by column, as the array of them it can be cast to (docs/types.md, Matrices)
			auto matrix = static_cast<TypeInfoMatrix const*>(type);
			result = LLVM::LLVMArrayType::get(llvm_type(generator, matrix->element_type), matrix->rows * matrix->columns);
		}
		else if (TypeInfoVariant::VECTOR == variant) {
			// A vector[bool, n]'s lanes are bytes of 0 or 1, as a bool is in memory
			auto vector = static_cast<TypeInfoVector const*>(type);
			mlir::Type lane = is_variant(vector->element_type, TypeInfoVariant::BOOLEAN)
				? integer_type(generator, 1) : llvm_type(generator, vector->element_type);
			result = mlir::VectorType::get({ static_cast<int64_t>(vector->count) }, lane);
		}
		else if (TypeInfoVariant::COMPLEX == variant || TypeInfoVariant::QUATERNION == variant) {
			// Its float parts, in order (TypeInfoComposite)
			auto composite = static_cast<TypeInfoComposite const*>(type);
			result = LLVM::LLVMArrayType::get(llvm_type(generator, composite->part_type), composite->parts);
		}
		else if (TypeInfoVariant::STRUCT == variant) {
			result = struct_type(generator, static_cast<TypeInfoStruct const*>(type));
		}
		else if (TypeInfoVariant::UNION == variant && static_cast<TypeInfoUnion const*>(type)->null_is_none) {
			// An optional of a pointer that's never null: the pointer, null for None; a relative one's offset, 0 for None
			TypeInfoPointer const* relative = relative_pointer_of(type);
			result = relative != nullptr ? integer_type(generator, relative->size) : pointer_type(generator);
		}
		else if (TypeInfoVariant::UNION == variant) {
			result = packed(generator, union_pieces(generator, static_cast<TypeInfoUnion const*>(type)));
		}
		else {
			result = LLVM::LLVMVoidType::get(generator.context);
		}
		generator.types[type] = result;
		return result;
	}

	// The most a value can be and still be passed or returned in registers, two of them (docs/calling_convention.md).
	constexpr size_t LARGEST_IN_REGISTERS = 16;

	// Whether a function uses Hemera's own convention, not a platform's one like .c that foreign code shares.
	static bool hemera_convention(TypeInfoFunction const* function) {
		return text_of(function->calling_convention).empty();
	}

	// Whether a parameter of a function is passed as a pointer to a copy the caller makes, being too large for registers.
	static bool parameter_by_pointer(TypeInfoFunction const* function, const FunctionInput& input) {
		return hemera_convention(function) && !input.is_varargs && input.type != nullptr && input.type->size > LARGEST_IN_REGISTERS;
	}

	// Whether a function's results are written through a pointer the caller passes first, being too large for registers.
	static bool result_through_pointer(TypeInfoFunction const* function) {
		if (!hemera_convention(function) || function->output.empty()) {
			return false;
		}
		size_t total = 0;
		for (const FunctionOutput& output : function->output) {
			total += output.type != nullptr ? output.type->size : 0;
		}
		return total > LARGEST_IN_REGISTERS;
	}

	// A function's results as one LLVM type: its result, or a struct of several, or void.
	static mlir::Type results_type(Generator& generator, TypeInfoFunction const* function) {
		if (function->output.size() == 1) {
			return llvm_type(generator, function->output[0].type);
		}
		if (function->output.size() > 1) {
			std::vector<mlir::Type> results;
			for (const FunctionOutput& output : function->output) {
				results.push_back(llvm_type(generator, output.type));
			}
			return LLVM::LLVMStructType::getLiteral(generator.context, results);
		}
		return LLVM::LLVMVoidType::get(generator.context);
	}

	/*
	 * A function's LLVM type: where its results go, if they're too large for registers, then the context, if it
	 * takes one, then its parameters, each too large for registers as a pointer; its result, or a struct of several.
	 */
	static LLVM::LLVMFunctionType function_type(Generator& generator, TypeInfoFunction const* function, bool with_context = true) {
		std::vector<mlir::Type> parameters;
		const bool through_pointer = result_through_pointer(function);
		if (through_pointer) {
			parameters.push_back(pointer_type(generator));
		}
		if (with_context) {
			parameters.push_back(pointer_type(generator));
		}
		for (const FunctionInput& input : function->input) {
			// Varargs are a view of them
			parameters.push_back(input.is_varargs ? view_type(generator)
				: parameter_by_pointer(function, input) ? pointer_type(generator) : llvm_type(generator, input.type));
		}
		mlir::Type result = through_pointer ? LLVM::LLVMVoidType::get(generator.context) : results_type(generator, function);
		return LLVM::LLVMFunctionType::get(result, parameters);
	}

	// ---------------------------------------------------------------------------------------------
	// Small helpers

	/*
	 * An integer constant. Of a 128-bit type it's a u64's bits, so 0xffffffffffffffff stays that: a number below 0 that may
	 * be one is made by constant_signed.
	 */
	static mlir::Value constant_int(Generator& generator, mlir::Type type, int64_t value) {
		// A vector's: the value in every lane
		if (auto vector = llvm::dyn_cast<mlir::VectorType>(type)) {
			const unsigned bits = vector.getElementType().getIntOrFloatBitWidth();
			return LLVM::ConstantOp::create(generator.builder, generator.loc, type,
				mlir::DenseElementsAttr::get(vector, llvm::APInt(bits, static_cast<uint64_t>(value), true)));
		}
		return LLVM::ConstantOp::create(generator.builder, generator.loc, type, value);
	}

	// An integer constant of any width with its sign carried up: -1 is every bit set.
	static mlir::Value constant_signed(Generator& generator, mlir::Type type, int64_t value) {
		if (llvm::isa<mlir::VectorType>(type)) {
			return constant_int(generator, type, value);
		}
		const llvm::APInt bits = llvm::APInt(64, static_cast<uint64_t>(value)).sextOrTrunc(type.getIntOrFloatBitWidth());
		return LLVM::ConstantOp::create(generator.builder, generator.loc, type, generator.builder.getIntegerAttr(type, bits));
	}

	// A lane's value as the vector holds it: a bool, an i1, as a byte.
	static mlir::Value as_lane(Generator& generator, mlir::Value value, mlir::Type vector_type) {
		mlir::Type lane = llvm::cast<mlir::VectorType>(vector_type).getElementType();
		if (value.getType() != lane && value.getType().isInteger(1)) {
			return LLVM::ZExtOp::create(generator.builder, generator.loc, lane, value);
		}
		return value;
	}

	// One value in every lane of a vector.
	static mlir::Value splat(Generator& generator, mlir::Value scalar, mlir::Type vector_type) {
		auto vector = llvm::cast<mlir::VectorType>(vector_type);
		mlir::Value lane = as_lane(generator, scalar, vector_type);
		mlir::Value first = LLVM::InsertElementOp::create(generator.builder, generator.loc,
			LLVM::PoisonOp::create(generator.builder, generator.loc, vector_type), lane,
			LLVM::ConstantOp::create(generator.builder, generator.loc, generator.builder.getI32Type(), 0));
		const llvm::SmallVector<int32_t> mask(static_cast<size_t>(vector.getNumElements()), 0);
		return LLVM::ShuffleVectorOp::create(generator.builder, generator.loc, first, first, mask);
	}

	static mlir::Value zero_of(Generator& generator, mlir::Type type) {
		return LLVM::ZeroOp::create(generator.builder, generator.loc, type);
	}

	static bool in_function(Generator& generator) {
		return generator.state != nullptr && generator.state->entry != nullptr;
	}

	// A stack slot for a value of an LLVM type, made at the start of the function.
	static mlir::Value make_raw_slot(Generator& generator, mlir::Type type, size_t alignment) {
		if (!in_function(generator)) {
			unsupported(generator, nullptr, "a constant's value needs memory to be generated, which isn't supported yet");
			return zero_of(generator, pointer_type(generator));
		}
		mlir::OpBuilder::InsertionGuard guard(generator.builder);
		generator.builder.setInsertionPointToStart(generator.state->entry);
		mlir::Value one = constant_int(generator, usize_type(generator), 1);
		return LLVM::AllocaOp::create(generator.builder, generator.loc, pointer_type(generator), type, one,
			static_cast<unsigned>(alignment));
	}

	static mlir::Value make_slot(Generator& generator, TypeInfo const* type) {
		return make_raw_slot(generator, llvm_type(generator, type), std::max<size_t>(type->alignment, 1));
	}

	static mlir::Value load(Generator& generator, TypeInfo const* type, mlir::Value address) {
		return LLVM::LoadOp::create(generator.builder, generator.loc, llvm_type(generator, type), address);
	}

	// Values bigger than this are zeroed with memset and copied with memmove, which LLVM handles far better
	// than loading and storing a large aggregate whole.
	constexpr size_t LARGEST_WHOLE_STORE = 64;

	/*
	 * The bytes a value of an LLVM type takes, as Hemera lays it out: integers, floating-point values, pointers,
	 * and arrays and packed structs of them, with no padding anywhere. 0 for anything else.
	 */
	static uint64_t aggregate_size(Generator& generator, mlir::Type type) {
		if (auto integer = mlir::dyn_cast<mlir::IntegerType>(type)) {
			return (integer.getWidth() + 7) / 8;
		}
		if (auto floating = mlir::dyn_cast<mlir::FloatType>(type)) {
			return (floating.getWidth() + 7) / 8;
		}
		if (mlir::isa<LLVM::LLVMPointerType>(type)) {
			return aggregate_size(generator, usize_type(generator));
		}
		if (auto array = mlir::dyn_cast<LLVM::LLVMArrayType>(type)) {
			return array.getNumElements() * aggregate_size(generator, array.getElementType());
		}
		if (auto structure = mlir::dyn_cast<LLVM::LLVMStructType>(type); structure && structure.isPacked()) {
			uint64_t total = 0;
			for (mlir::Type field : structure.getBody()) {
				const uint64_t size = aggregate_size(generator, field);
				if (size == 0) {
					return 0;
				}
				total += size;
			}
			return total;
		}
		return 0;
	}

	// Where the part of an aggregate at path starts, in bytes, and its type; false if aggregate_size can't say.
	static bool part_offset(Generator& generator, mlir::Type type, llvm::ArrayRef<int64_t> path, uint64_t& offset, mlir::Type& part) {
		offset = 0;
		part = type;
		for (int64_t index : path) {
			if (auto array = mlir::dyn_cast<LLVM::LLVMArrayType>(part)) {
				const uint64_t element = aggregate_size(generator, array.getElementType());
				if (element == 0) {
					return false;
				}
				offset += element * static_cast<uint64_t>(index);
				part = array.getElementType();
			}
			else if (auto structure = mlir::dyn_cast<LLVM::LLVMStructType>(part); structure && structure.isPacked()) {
				for (int64_t i = 0; i < index; ++i) {
					const uint64_t size = aggregate_size(generator, structure.getBody()[static_cast<size_t>(i)]);
					if (size == 0) {
						return false;
					}
					offset += size;
				}
				part = structure.getBody()[static_cast<size_t>(index)];
			}
			else {
				return false;
			}
		}
		return true;
	}

	static mlir::Value offset_address(Generator& generator, mlir::Value address, size_t offset);
	static void store_defaults(Generator& generator, TypeInfo* type, mlir::Value address);

	/*
	 * Whether nothing after op in its block, up to where code is being generated, could write memory: what only reads
	 * it, like loading the address a value is then stored to, is fine.
	 */
	static bool nothing_written_since(Generator& generator, mlir::Operation* op) {
		if (op->getBlock() != generator.builder.getInsertionBlock()) {
			return false;
		}
		for (mlir::Operation* next = op->getNextNode(); next != nullptr; next = next->getNextNode()) {
			if (mlir::isMemoryEffectFree(next)) {
				continue;
			}
			auto effects = mlir::dyn_cast<mlir::MemoryEffectOpInterface>(next);
			if (effects == nullptr || !effects.onlyHasEffect<mlir::MemoryEffects::Read>()) {
				return false;
			}
		}
		return true;
	}

	/*
	 * A value stored whole has LLVM split it into a value per element, which for a large one is slow to
	 * generate code for, or more than instruction selection can hold. So a large value is stored in parts:
	 * a zero with memset; one just loaded, with nothing written since, with memmove from where it was; and
	 * one built by inserting parts into a zero, like a struct literal, with memset and then each part.
	 */
	static mlir::Value constant_global(Generator& generator, mlir::Type type, size_t alignment, const std::string& name,
		const std::function<mlir::Value()>& build);

	static void store(Generator& generator, mlir::Value value, mlir::Value address) {
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		const uint64_t size = in_function(generator) ? aggregate_size(generator, value.getType()) : 0;
		if (size <= LARGEST_WHOLE_STORE) {
			LLVM::StoreOp::create(b, l, value, address);
			return;
		}
		mlir::Value bytes = constant_int(generator, usize_type(generator), static_cast<int64_t>(size));
		if (auto zero = value.getDefiningOp<LLVM::ZeroOp>()) {
			LLVM::MemsetOp::create(b, l, address, constant_int(generator, integer_type(generator, 1), 0), bytes, false);
			if (zero->use_empty()) {
				zero->erase();
			}
			return;
		}
		if (auto loaded = value.getDefiningOp<LLVM::LoadOp>(); loaded && !loaded.getVolatile_() && nothing_written_since(generator, loaded)) {
			LLVM::MemmoveOp::create(b, l, address, loaded.getAddr(), bytes, false);
			if (loaded->use_empty()) {
				loaded->erase();
			}
			return;
		}
		// The parts inserted, innermost first, down to the zero they were inserted into
		std::vector<LLVM::InsertValueOp> inserts;
		mlir::Value whole = value;
		while (auto insert = whole.getDefiningOp<LLVM::InsertValueOp>()) {
			inserts.push_back(insert);
			whole = insert.getContainer();
		}
		const bool from_nothing = whole.getDefiningOp<LLVM::ZeroOp>() || whole.getDefiningOp<LLVM::UndefOp>()
			|| whole.getDefiningOp<LLVM::PoisonOp>();
		bool placed = from_nothing && !inserts.empty();
		std::vector<std::pair<uint64_t, mlir::Value>> parts;
		for (auto each = inserts.rbegin(); placed && each != inserts.rend(); ++each) {
			uint64_t offset = 0;
			mlir::Type part;
			placed = part_offset(generator, value.getType(), each->getPosition(), offset, part);
			parts.emplace_back(offset, each->getValue());
		}
		if (placed) {
			/*
			 * A large part just loaded, like a nested struct's defaults built in a slot, is copied first, while nothing has
			 * been written since it was loaded: after the memset, it would be stored whole. The memset then zeroes only
			 * what's around the parts copied.
			 */
			std::vector<std::pair<uint64_t, uint64_t>> copied;
			std::vector<std::pair<uint64_t, mlir::Value>> rest;
			for (const auto& [offset, part] : parts) {
				const uint64_t part_size = aggregate_size(generator, part.getType());
				auto loaded = part.getDefiningOp<LLVM::LoadOp>();
				if (part_size > LARGEST_WHOLE_STORE && loaded && !loaded.getVolatile_() && nothing_written_since(generator, loaded)) {
					LLVM::MemmoveOp::create(b, l, offset_address(generator, address, offset), loaded.getAddr(),
						constant_int(generator, usize_type(generator), static_cast<int64_t>(part_size)), false);
					copied.emplace_back(offset, offset + part_size);
					continue;
				}
				rest.emplace_back(offset, part);
			}
			std::sort(copied.begin(), copied.end());
			uint64_t zeroed = 0;
			auto zero_up_to = [&](uint64_t end) {
				if (end > zeroed) {
					LLVM::MemsetOp::create(b, l, offset_address(generator, address, zeroed),
						constant_int(generator, integer_type(generator, 1), 0),
						constant_int(generator, usize_type(generator), static_cast<int64_t>(end - zeroed)), false);
				}
			};
			for (const auto& [start, end] : copied) {
				zero_up_to(start);
				zeroed = std::max(zeroed, end);
			}
			zero_up_to(size);
			for (const auto& [offset, part] : rest) {
				store(generator, part, offset_address(generator, address, offset));
			}
			/*
			 * The inserts, now unused, taken away, outermost first, and what they were inserted into: left, an
			 * unoptimized build's instruction selection still visits them, and a large one's operands, one for each
			 * of its scalars, can pass the 65535 a node holds (an -O0 build crashed on a struct holding 64 KiB)
			 */
			for (LLVM::InsertValueOp each : inserts) {
				if (each->use_empty()) {
					each->erase();
				}
			}
			if (mlir::Operation* base = whole.getDefiningOp(); base != nullptr && base->use_empty()) {
				base->erase();
			}
			return;
		}
		// A large constant, like a table or #file_data's bytes: kept in a read-only global and copied, since
		// storing it whole has LLVM split it into a store for every few bytes, which takes a long time to compile
		if (auto constant = value.getDefiningOp<LLVM::ConstantOp>()) {
			const mlir::Attribute contents = constant.getValue();
			const mlir::Type type = value.getType();
			mlir::Value from = constant_global(generator, type, 8, std::format("stored.{}", generator.compile_time_globals++),
				[&]() { return LLVM::ConstantOp::create(b, l, type, contents); });
			LLVM::MemcpyOp::create(b, l, address, from, bytes, false);
			if (constant->use_empty()) {
				constant->erase();
			}
			return;
		}
		LLVM::StoreOp::create(b, l, value, address);
	}

	// Zero the value of type at address.
	static void store_zero(Generator& generator, TypeInfo* type, mlir::Value address) {
		if (type != nullptr && type->size > LARGEST_WHOLE_STORE) {
			LLVM::MemsetOp::create(generator.builder, generator.loc, address, constant_int(generator, integer_type(generator, 1), 0),
				constant_int(generator, usize_type(generator), static_cast<int64_t>(type->size)), false);
			return;
		}
		store(generator, zero_of(generator, llvm_type(generator, type)), address);
	}

	static mlir::Value extract(Generator& generator, mlir::Value whole, int64_t index) {
		return LLVM::ExtractValueOp::create(generator.builder, generator.loc, whole, llvm::ArrayRef<int64_t>{ index });
	}

	static mlir::Value insert(Generator& generator, mlir::Value whole, mlir::Value part, llvm::ArrayRef<int64_t> path) {
		return LLVM::InsertValueOp::create(generator.builder, generator.loc, whole, part, path);
	}

	static mlir::Value union_of_tag(Generator& generator, TypeInfo const* type, int64_t tag) {
		mlir::Type whole = llvm_type(generator, type);
		mlir::Type first = mlir::cast<LLVM::LLVMStructType>(whole).getBody()[0];
		return insert(generator, zero_of(generator, whole), constant_int(generator, first, tag), { 0 });
	}

	// The types of an LLVM struct's or array's elements.
	static std::vector<mlir::Type> element_types(mlir::Type type) {
		if (auto structure = mlir::dyn_cast<LLVM::LLVMStructType>(type)) {
			return std::vector<mlir::Type>(structure.getBody().begin(), structure.getBody().end());
		}
		if (auto array = mlir::dyn_cast<LLVM::LLVMArrayType>(type)) {
			return std::vector<mlir::Type>(array.getNumElements(), array.getElementType());
		}
		return {};
	}

	/*
	 * A constant's part put in its element of whole. A part may have a shape of its own, like a union's variant
	 * (make_variant), which isn't the element's type: then whole is remade as a packed struct with the part's
	 * shape in its place, which is laid out the same, and a global takes as its type (global_for).
	 */
	static mlir::Value insert_shaped(Generator& generator, mlir::Value whole, mlir::Value part, int64_t index) {
		std::vector<mlir::Type> elements = element_types(whole.getType());
		if (index < 0 || static_cast<size_t>(index) >= elements.size() || elements[static_cast<size_t>(index)] == part.getType()) {
			return insert(generator, whole, part, { index });
		}
		elements[static_cast<size_t>(index)] = part.getType();
		mlir::Value result = zero_of(generator, packed(generator, elements));
		for (size_t i = 0; i < elements.size(); ++i) {
			if (static_cast<int64_t>(i) != index) {
				result = insert(generator, result, extract(generator, whole, static_cast<int64_t>(i)), { static_cast<int64_t>(i) });
			}
		}
		return insert(generator, result, part, { index });
	}

	/*
	 * The same, for an element at a path into whole, through structs included with using, which may have a part
	 * with a shape of its own in it already.
	 */
	static mlir::Value insert_shaped(Generator& generator, mlir::Value whole, mlir::Value part, llvm::ArrayRef<int64_t> path) {
		if (path.size() > 1) {
			part = insert_shaped(generator, extract(generator, whole, path[0]), part, path.drop_front());
		}
		return insert_shaped(generator, whole, part, path[0]);
	}

	// A count and a pointer, as a string or view.
	static mlir::Value make_view(Generator& generator, mlir::Value count, mlir::Value data) {
		mlir::Value result = LLVM::UndefOp::create(generator.builder, generator.loc, view_type(generator));
		result = insert(generator, result, count, { 0 });
		return insert(generator, result, data, { 1 });
	}

	static Emitted value(mlir::Value v, TypeInfo* type) {
		Emitted result;
		result.kind = ValueKind::VALUE;
		result.value = v;
		result.type = type;
		return result;
	}

	static Emitted location(mlir::Value address, TypeInfo* type) {
		Emitted result;
		result.kind = ValueKind::VALUE;
		result.address = address;
		result.type = type;
		return result;
	}

	static mlir::Value value_of(Generator& generator, const Emitted& emitted);

	// A value's address: its own, for a location, or a new slot holding it.
	static mlir::Value address_of(Generator& generator, const Emitted& emitted) {
		// A relative pointer's place holds an offset: what's read from it, in a slot of its own
		if (emitted.address && emitted.relative == nullptr) {
			return emitted.address;
		}
		if (emitted.relative != nullptr) {
			mlir::Value slot = make_slot(generator, emitted.type);
			store(generator, value_of(generator, emitted), slot);
			return slot;
		}
		mlir::Value slot = make_slot(generator, emitted.type);
		store(generator, emitted.value, slot);
		return slot;
	}

	static mlir::Value emit_constant_value(Generator& generator, Declaration* declaration, TypeInfo* type, const ast::Node* where);
	static mlir::Value type_descriptor(Generator& generator, TypeInfo const* type);
	static mlir::Value strings_equal(Generator& generator, mlir::Value left, mlir::Value right);
	static mlir::Value values_equal(Generator& generator, mlir::Value left, mlir::Value right, TypeInfo const* type);
	static bool array_swizzle(std::string_view name, size_t count, std::vector<int64_t>& indices);
	static Emitted emit_swizzle(Generator& generator, const Emitted& current, TypeInfoArray const* array,
		const std::vector<int64_t>& indices, TypeInfo* result_type);
	static TypeInfoArray const* arithmetic_array(TypeInfo const* type);
	static std::optional<uint64_t> target_member(Generator& generator, InternedString name, TypeInfo const* type);

	/*
	 * docs/types.md, Relative Pointers: the pointer a relative pointer of type at address holds, its offset from its own
	 * address added to that address; for an optional one, null at offset 0.
	 */
	static mlir::Value read_relative(Generator& generator, TypeInfo const* type, mlir::Value address) {
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		TypeInfoPointer const* relative = relative_pointer_of(type);
		mlir::Type wide = usize_type(generator);
		mlir::Value offset = LLVM::LoadOp::create(b, l, integer_type(generator, relative->size), address);
		mlir::Value distance = relative->size < POINTER_SIZE ? static_cast<mlir::Value>(LLVM::SExtOp::create(b, l, wide, offset)) : offset;
		mlir::Value at = LLVM::PtrToIntOp::create(b, l, wide, address);
		mlir::Value pointer = LLVM::IntToPtrOp::create(b, l, pointer_type(generator), static_cast<mlir::Value>(LLVM::AddOp::create(b, l, at, distance)));
		if (TypeInfoVariant::UNION != base(type)->variant) {
			return pointer;
		}
		mlir::Value none = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, offset, constant_int(generator, offset.getType(), 0));
		return LLVM::SelectOp::create(b, l, none, zero_of(generator, pointer_type(generator)), pointer);
	}

	static void fail_check(Generator& generator, const ast::Node* where, const std::string& message);
	static void emit_if(Generator& generator, mlir::Value condition, const std::function<bool()>& then,
		const std::function<bool()>& otherwise);

	/*
	 * Set the relative pointer of type at address to pointer: the difference between where it points and the
	 * relative pointer's own address, or for an optional one, 0 for null. A difference too large for it, or 0, which
	 * points at the relative pointer itself and would read as None, fails the check, at where.
	 */
	static void write_relative(Generator& generator, TypeInfo const* type, mlir::Value pointer, mlir::Value address,
		const ast::Node* where) {

		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		TypeInfoPointer const* relative = relative_pointer_of(type);
		mlir::Type wide = usize_type(generator);
		mlir::Type narrow = integer_type(generator, relative->size);
		mlir::Value distance = LLVM::SubOp::create(b, l, LLVM::PtrToIntOp::create(b, l, wide, pointer),
			LLVM::PtrToIntOp::create(b, l, wide, address));
		mlir::Value offset = relative->size < POINTER_SIZE ? static_cast<mlir::Value>(LLVM::TruncOp::create(b, l, narrow, distance))
			: distance;
		if (in_function(generator)) {
			// It fits, and isn't 0: a relative pointer to itself, which an optional one would read as None
			mlir::Value fits = relative->size < POINTER_SIZE
				? static_cast<mlir::Value>(LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, LLVM::SExtOp::create(b, l, wide, offset), distance))
				: constant_int(generator, integer_type(generator, 1), 1);
			mlir::Value elsewhere = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::ne, distance, constant_int(generator, wide, 0));
			mlir::Value good = LLVM::AndOp::create(b, l, fits, elsewhere);
			if (TypeInfoVariant::UNION == base(type)->variant) {
				mlir::Value null = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, pointer, zero_of(generator, pointer_type(generator)));
				good = LLVM::OrOp::create(b, l, good, null);
			}
			mlir::Value bad = LLVM::XOrOp::create(b, l, good, constant_int(generator, good.getType(), 1));
			emit_if(generator, bad, [&]() {
				fail_check(generator, where, std::format("a relative pointer is set to point at itself, or further than its {} "
					"bits of offset from where it's stored reach", relative->size * 8));
				return true;
			}, nullptr);
		}
		if (TypeInfoVariant::UNION == base(type)->variant) {
			mlir::Value null = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, pointer, zero_of(generator, pointer_type(generator)));
			offset = LLVM::SelectOp::create(b, l, null, constant_int(generator, narrow, 0), offset);
		}
		LLVM::StoreOp::create(b, l, offset, address);
	}

	static mlir::Value value_of(Generator& generator, const Emitted& emitted) {
		if (emitted.value) {
			return emitted.value;
		}
		// A type as a value: its descriptor
		if (ValueKind::TYPE == emitted.kind && emitted.type != nullptr) {
			return type_descriptor(generator, emitted.type);
		}
		if (emitted.constant != nullptr && !in_function(generator)) {
			return emit_constant_value(generator, emitted.constant, emitted.constant->value_type, nullptr);
		}
		if (emitted.address && emitted.relative != nullptr) {
			return read_relative(generator, emitted.relative, emitted.address);
		}
		if (emitted.address && emitted.type != nullptr && relative_pointer_of(emitted.type) != nullptr) {
			return read_relative(generator, emitted.type, emitted.address);
		}
		if (emitted.address && emitted.type != nullptr) {
			return load(generator, emitted.type, emitted.address);
		}
		return zero_of(generator, llvm_type(generator, emitted.type != nullptr ? emitted.type : BUILTIN_int));
	}

	// The address of a byte offset from a pointer.
	static mlir::Value offset_address(Generator& generator, mlir::Value address, size_t offset) {
		if (offset == 0) {
			return address;
		}
		llvm::SmallVector<LLVM::GEPArg> indices{ static_cast<int32_t>(offset) };
		return LLVM::GEPOp::create(generator.builder, generator.loc, pointer_type(generator), integer_type(generator, 1),
			address, indices);
	}

	// The address of an element of type at index, from where the elements start.
	static mlir::Value element_address(Generator& generator, mlir::Value data, TypeInfo const* element, mlir::Value index) {
		return LLVM::GEPOp::create(generator.builder, generator.loc, pointer_type(generator), llvm_type(generator, element),
			data, mlir::ValueRange{ index });
	}

	static const CheckedNode* checked(Generator& generator, const ast::Node* node) {
		if (generator.state == nullptr || generator.state->checked == nullptr) {
			return nullptr;
		}
		auto iter = generator.state->checked->nodes.find(node);
		return iter == generator.state->checked->nodes.end() ? nullptr : &iter->second;
	}

	static const CheckedNode* head_of(Generator& generator, const ast::Node* node) {
		if (generator.state == nullptr || generator.state->checked == nullptr) {
			return nullptr;
		}
		auto iter = generator.state->checked->heads.find(node);
		return iter == generator.state->checked->heads.end() ? nullptr : &iter->second;
	}

	static bool is_untyped(ValueKind kind) {
		return ValueKind::UNTYPED_INTEGER == kind || ValueKind::UNTYPED_FLOAT == kind
			|| ValueKind::UNTYPED_STRING == kind || ValueKind::UNTYPED_BOOLEAN == kind
			|| ValueKind::UNTYPED_CHARACTER == kind
			|| ValueKind::UNTYPED_COMPLEX == kind || ValueKind::UNTYPED_QUATERNION == kind
			|| ValueKind::NULL_VALUE == kind;
	}

	/*
	 * The type an untyped value takes where nothing else decides: an int, an f64, a c128, a q256, a string, a bool,
	 * a char.
	 */
	static TypeInfo* usual(ValueKind kind) {
		return ValueKind::UNTYPED_FLOAT == kind ? BUILTIN_f64
			: ValueKind::UNTYPED_CHARACTER == kind ? BUILTIN_char
			: ValueKind::UNTYPED_COMPLEX == kind ? BUILTIN_c128
			: ValueKind::UNTYPED_QUATERNION == kind ? BUILTIN_q256
			: ValueKind::UNTYPED_STRING == kind ? BUILTIN_string
			: ValueKind::UNTYPED_BOOLEAN == kind ? BUILTIN_bool
			: ValueKind::NULL_VALUE == kind ? BUILTIN_rawptr
			: BUILTIN_int;
	}

	// Whether an untyped value can be a value of type directly, like 5 a u8 or 0.5 an f32.
	static bool takes_untyped(ValueKind kind, TypeInfo const* type) {
		TypeInfo const* target = base(type);
		if (target == nullptr) {
			return false;
		}
		const TypeInfoVariant variant = target->variant;
		const bool composite = TypeInfoVariant::COMPLEX == variant || TypeInfoVariant::QUATERNION == variant;
		if (ValueKind::UNTYPED_INTEGER == kind) {
			return TypeInfoVariant::INTEGER == variant || TypeInfoVariant::FLOAT == variant
				|| TypeInfoVariant::CHAR == variant || TypeInfoVariant::ENUM == variant || composite;
		}
		if (ValueKind::UNTYPED_FLOAT == kind) {
			return TypeInfoVariant::FLOAT == variant || composite;
		}
		if (ValueKind::UNTYPED_COMPLEX == kind) {
			return composite;
		}
		if (ValueKind::UNTYPED_QUATERNION == kind) {
			return TypeInfoVariant::QUATERNION == variant;
		}
		if (ValueKind::UNTYPED_STRING == kind) {
			return TypeInfoVariant::STRING == variant;
		}
		if (ValueKind::UNTYPED_BOOLEAN == kind) {
			return TypeInfoVariant::BOOLEAN == variant;
		}
		// A char, or a u8: its one byte
		if (ValueKind::UNTYPED_CHARACTER == kind) {
			return TypeInfoVariant::CHAR == variant || is_byte(target);
		}
		return ValueKind::NULL_VALUE == kind && (TypeInfoVariant::POINTER == variant || TypeInfoVariant::STRING == variant
			|| TypeInfoVariant::FUNCTION == variant || TypeInfoVariant::UNION == variant);
	}

	// The type an optional or result holds: Some's or Ok's.
	static TypeInfo* held_type(TypeInfo const* type) {
		auto union_type = static_cast<TypeInfoUnion const*>(base(type));
		const size_t some = union_type->value_index();
		return some < union_type->variants.size() && !union_type->variants[some].types.empty() ? union_type->variants[some].types[0] : nullptr;
	}

	// Which variant of an optional or a result holds its value: Some or Ok.
	static size_t value_variant(TypeInfo const* type) {
		return static_cast<TypeInfoUnion const*>(base(type))->value_index();
	}

	// The type an untyped value is generated as, where it's used as expected.
	static TypeInfo* untyped_as(ValueKind kind, TypeInfo* expected) {
		if (takes_untyped(kind, expected)) {
			return expected;
		}
		// An optional's or result's value: 5 as an int?, made Some(5) by converting
		if (is_variant(expected, TypeInfoVariant::UNION) && takes_untyped(kind, held_type(expected))) {
			return held_type(expected);
		}
		return usual(kind);
	}

	// The type a node was checked as, or for an untyped one, the type it's used as.
	static TypeInfo* type_at(Generator& generator, const ast::Node* node, TypeInfo* expected) {
		const CheckedNode* found = checked(generator, node);
		if (found == nullptr) {
			return expected;
		}
		if (is_untyped(found->kind)) {
			return untyped_as(found->kind, expected);
		}
		return found->type;
	}

	static Declaration* base_declaration_named(Generator& generator, std::string_view folder, std::string_view name) {
		std::scoped_lock<std::mutex> lock(generator.names.mutex);
		auto iter = generator.names.declarations.find(std::make_pair(intern(std::format("{}{}", BASE_PACKAGE_PREFIX, folder)),
			intern(std::string(name))));
		return iter != generator.names.declarations.end() ? iter->second : nullptr;
	}

	// ---------------------------------------------------------------------------------------------
	// Functions and strings, made as they're first used

	// The symbol an #export is exported as: its #link_name's, or else its own name (docs/directives.md, #export).
	static std::string export_symbol(const Declaration* declaration) {
		return text_of(declaration->link_name != nullptr ? declaration->link_name : declaration->name);
	}

	static std::string symbol_for(Generator& generator, Declaration* declaration) {
		std::string package = text_of(declaration->package_path);
		const size_t slash = package.find_last_of("/\\");
		std::string name = std::format("{}.{}", slash == std::string::npos ? package : package.substr(slash + 1),
			text_of(declaration->name));
		std::string unique = name;
		for (int i = 2; generator.symbols.contains(unique); ++i) {
			unique = std::format("{}.{}", name, i);
		}
		generator.symbols.insert(unique);
		return unique;
	}

	// The directive after a declaration's name, like #export in main #export, or null if it has none of that name.
	static ast::Node* name_directive(Declaration* declaration, std::string_view directive) {
		ast::Node* names_node = declaration->node->children[0];
		std::vector<ast::Node*> names{ names_node };
		if (ast::NodeType::LIST == names_node->node_type) {
			names.assign(names_node->children.begin(), names_node->children.end());
		}
		for (ast::Node* name : names) {
			if (name->value.value == nullptr || *name->value.value != *declaration->name) {
				continue;
			}
			for (ast::Node* child : name->children) {
				if (is_text(child->value.value, directive)) {
					return child;
				}
			}
		}
		return nullptr;
	}

	// Whether a declaration's name has a directive after it, like main #export.
	static bool has_name_directive(Declaration* declaration, std::string_view directive) {
		return name_directive(declaration, directive) != nullptr;
	}

	// The name a #test(CASES) directive gives its cases by, like DIGEST_CASES; empty for a #test without them.
	static std::string test_cases_of(Declaration* declaration) {
		ast::Node* directive = name_directive(declaration, "#test");
		if (directive == nullptr) {
			return {};
		}
		for (ast::Node* argument : directive->children) {
			if (ast::NodeType::PAREN_GROUP != argument->node_type && argument->value.value != nullptr) {
				return text_of(argument->value.value);
			}
		}
		return {};
	}

	// The arguments of a #tags(...) directive, like SLOW and testing.NETWORK, each a tree; none without one.
	static std::vector<const ast::Node*> test_tags_of(Declaration* declaration) {
		std::vector<const ast::Node*> tags;
		ast::Node* directive = name_directive(declaration, "#tags");
		if (directive == nullptr) {
			return tags;
		}
		for (ast::Node* argument : directive->children) {
			if (ast::NodeType::PAREN_GROUP != argument->node_type) {
				tags.push_back(argument);
			}
		}
		return tags;
	}

	static bool has_convention(TypeInfoFunction const* function, std::string_view convention) {
		return text_of(function->calling_convention).find(convention) != std::string::npos;
	}

	/*
	 * Whether Hemera's own functions are called with System V's convention though the target's C
	 * convention is another: on Windows x64, so the fiber switches and morestack are the same as
	 * elsewhere (docs/calling_convention.md, Windows x64).
	 */
	static bool system_v_on_windows(const Options& options) {
		return OSType::Win32 == options.os && ArchType::x86_64 == options.architecture;
	}

	// The LLVM convention functions of a type are called with.
	static LLVM::cconv::CConv convention_of(Generator& generator, TypeInfoFunction const* function) {
		if (has_convention(function, "interrupt")) {
			// Entered through the IDT with a pointer to what the CPU pushed (LLVM's x86_intrcc)
			return LLVM::cconv::CConv::X86_INTR;
		}
		if (text_of(function->calling_convention).empty() && system_v_on_windows(*generator.options)) {
			return LLVM::cconv::CConv::X86_64_SysV;
		}
		return LLVM::cconv::CConv::C;
	}

	// The function a freestanding program starts at (docs/compilation.md, Freestanding Programs).
	static bool is_freestanding_entry(Generator& generator, Declaration* declaration) {
		return declaration != nullptr && !generator.options->startup_code && declaration->generic == nullptr
			&& text_of(declaration->name) == generator.options->entry && declaration->package_path != nullptr
			&& *declaration->package_path == *generator.input_package;
	}

	/*
	 * Whether a function is called with a context: not #no_context, interrupt or entry functions
	 * (docs/control_flow.md, Functions Without a Context).
	 */
	static bool takes_context(Generator& generator, TypeInfoFunction const* function, Declaration* declaration) {
		(void)generator;
		(void)declaration;
		return !function->no_context && !has_convention(function, "entry") && !has_convention(function, "interrupt");
	}

	/*
	 * Whether a function is a callback from foreign code: .c, with a context, which a shim finds for
	 * it (docs/calling_convention.md, Calls to Foreign Code). Its symbol, and its value, are the
	 * shim's, which takes no context; Hemera code calling it by name calls its body directly.
	 */
	static bool is_callback(Generator& generator, TypeInfoFunction const* function) {
		return has_convention(function, "c") && takes_context(generator, function, nullptr);
	}

	// ---------------------------------------------------------------------------------------------
	// Entry functions (docs/calling_convention.md, Entry Functions): their generated code is module-level
	// assembly around the body, which is an ordinary function taking the frame

	static bool is_entry_function(TypeInfoFunction const* function) {
		return has_convention(function, "entry");
	}

	// The general registers, in the order they're pushed: the reverse of RegisterFrame's, which is lowest first.
	static constexpr std::string_view FRAME_REGISTERS[] = {
		"rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rbp", "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15",
	};

	// Where RegisterFrame's fields are, from its start (base/intrinsics/x86_64/x86_64.hsc).
	constexpr int FRAME_RCX = 96;
	constexpr int FRAME_R11 = 32;
	constexpr int FRAME_RIP = 136;
	constexpr int FRAME_CS = 144;
	constexpr int FRAME_RFLAGS = 152;
	constexpr int FRAME_SS = 168;
	// From the vector, where the stack pointer is once the general registers are popped, to the saved rsp
	constexpr int VECTOR_TO_RSP = 40;

	/*
	 * Whether this build has hardware control-flow integrity (docs/compilation.md, Control-Flow Integrity): its option,
	 * on an ELF target for x86-64, AArch64 or RISC-V, where the landing pads, signed returns and their notes are; not
	 * Windows, UEFI or macOS.
	 */
	static bool control_flow_integrity(const Options& options) {
		return options.control_flow_integrity && OSType::Win32 != options.os && OSType::UEFI != options.os
			&& OSType::MacOSX != options.os && (ArchType::x86_64 == options.architecture || ArchType::aarch64 == options.architecture
				|| ArchType::riscv64 == options.architecture);
	}

	/*
	 * RISC-V's landing pad with control-flow integrity: lpad 0, which takes any label, as Hemera's indirect branches set
	 * none; written as its encoding, auipc zero, 0, so the assembler needn't have Zicfilp. It has to be at a 4-byte
	 * boundary. Nothing without.
	 */
	static std::string_view riscv64_landing_pad(bool cfi) {
		return cfi ? "\tauipc zero, 0\n" : "";
	}

	/*
	 * A call on RISC-V whose continuation an indirect jump may reach, as the resume loop's does, with symbol defined at
	 * the continuation if it's not empty: with control-flow integrity at a 4-byte boundary and neither compressed nor
	 * relaxed, so the landing pad after it is at one too.
	 */
	static std::string riscv64_call_landing(bool cfi, std::string_view call, std::string_view symbol = {}) {
		const std::string label = symbol.empty() ? std::string() : std::format("{}:\n", symbol);
		if (!cfi) {
			return std::format("\t{}\n{}", call, label);
		}
		return std::format("\t.p2align 2\n\t.option push\n\t.option norvc\n\t.option norelax\n\t{}\n\t.option pop\n{}{}", call,
			label, riscv64_landing_pad(cfi));
	}

	// Zicfiss's instructions, for the assembler, which isn't given the extension: one, inside its own .option arch
	static std::string riscv64_shadow_stack(std::string_view instruction) {
		return std::format("\t.option push\n\t.option arch, +zicfiss\n\t{}\n\t.option pop\n", instruction);
	}

	/*
	 * A hand-written return's check against the shadow stack, sspopchk ra, as LLVM's epilogues have; with the target's
	 * +branch-to-sspopchk (Hemera's LLVM patch 0011), reached by a branch to it as theirs are.
	 */
	static std::string riscv64_shadow_pop(bool branch) {
		return std::string(branch ? "\tbeq zero, zero, .+4\n" : "") + riscv64_shadow_stack("sspopchk ra");
	}

	// The landing pad an indirect branch may land on, with control-flow integrity: endbr64 or bti; nothing without.
	static std::string_view landing_pad(bool cfi, bool aarch64, bool call = true) {
		if (!cfi) {
			return "";
		}
		if (aarch64) {
			return call ? "\tbti c\n" : "\tbti j\n";
		}
		return "\tendbr64\n";
	}

	static std::string push_registers() {
		std::string text;
		for (std::string_view name : FRAME_REGISTERS) {
			text += std::format("\tpushq %{}\n", name);
		}
		return text;
	}

	static std::string pop_registers() {
		std::string text;
		for (size_t i = std::size(FRAME_REGISTERS); i > 0; --i) {
			text += std::format("\tpopq %{}\n", FRAME_REGISTERS[i - 1]);
		}
		return text;
	}

	/*
	 * The frame is complete: call the body with it. rbp is cleared so stack walks end here, and the
	 * direction flag, which user code may have set, is cleared as the body expects. So is the alignment
	 * check flag: an interrupt gate leaves it as user code had it, and with SMAP it would let the kernel
	 * reach user memory. Through the flags rather than clac, which CPUs without SMAP don't have.
	 */
	static std::string call_body(std::string_view body) {
		return std::format("\txorl %ebp, %ebp\n\tcld\n\tpushfq\n\tandq $-262145, (%rsp)\n\tpopfq\n\tmovq %rsp, %rdi\n\tcall {}\n",
			assembly_name(body));
	}

	/*
	 * A .entry function: entered from the stubs entry_points makes, with the vector and an error code
	 * pushed after what the CPU pushed. symbol decides swapgs from the interrupted cs; symbol.paranoid,
	 * for NMIs, double faults and machine checks, which can arrive between a swapgs and the iretq or
	 * sysretq after it, decides from IA32_GS_BASE: a kernel's is in the upper half.
	 */
	static std::string entry_assembly(std::string_view symbol, std::string_view body, bool returns) {
		auto leave = [&](std::string_view swap_back) {
			if (!returns) {
				return std::string("\tud2\n");
			}
			return std::format("{}{}\taddq $16, %rsp\n\tiretq\n", swap_back, pop_registers());
		};
		std::string text = std::format("\t.text\n\t.p2align 4\n{}:\n", assembly_name(symbol));
		text += push_registers();
		text += std::format("\ttestb $3, {}(%rsp)\n\tjz 1f\n\tswapgs\n1:\n", FRAME_CS);
		text += call_body(body);
		text += leave(std::format("\ttestb $3, {}(%rsp)\n\tjz 2f\n\tswapgs\n2:\n", FRAME_CS));
		text += std::format("\t.p2align 4\n{}:\n", assembly_name(std::string(symbol) + ".paranoid"));
		text += push_registers();
		// rbx, which the body preserves, remembers whether this swapped
		text += "\tmovl $0xc0000101, %ecx\n\trdmsr\n\txorl %ebx, %ebx\n\ttestl %edx, %edx\n\tjs 1f\n\tswapgs\n\tmovl $1, %ebx\n1:\n";
		text += call_body(body);
		text += leave("\ttestl %ebx, %ebx\n\tjz 2f\n\tswapgs\n2:\n");
		return text;
	}

	/*
	 * A .syscall_entry function: SYSCALL pushes nothing and leaves the user's stack, so this switches
	 * to the kernel stack in the x86_64.SyscallScratch the gs base points at, and builds the frame:
	 * rip from rcx, rflags from r11, and cs and ss as SYSRET will load them, from IA32_STAR.
	 */
	static std::string syscall_entry_assembly(std::string_view symbol, std::string_view body, bool cfi) {
		std::string text = std::format("\t.text\n\t.p2align 4\n{}:\n{}", assembly_name(symbol), landing_pad(cfi, false));
		text += "\tswapgs\n\tmovq %rsp, %gs:8\n\tmovq %gs:0, %rsp\n";
		// ss, rsp, rflags, cs, rip, the error code and the vector
		text += "\tpushq $0\n\tpushq %gs:8\n\tpushq %r11\n\tpushq $0\n\tpushq %rcx\n\tpushq $0\n\tpushq $-1\n";
		text += push_registers();
		text += "\tmovl $0xc0000081, %ecx\n\trdmsr\n\tshrl $16, %edx\n";
		text += std::format("\tleal 16(%rdx), %eax\n\torl $3, %eax\n\tmovq %rax, {}(%rsp)\n", FRAME_CS);
		text += std::format("\tleal 8(%rdx), %eax\n\torl $3, %eax\n\tmovq %rax, {}(%rsp)\n", FRAME_SS);
		text += call_body(body);
		text += "\tud2\n";
		return text;
	}

	// The vectors the CPU pushes an error code for (Intel SDM Vol. 3A §7.15).
	static bool pushes_error_code(int vector) {
		return vector == 8 || (vector >= 10 && vector <= 14) || vector == 17 || vector == 21 || vector == 29 || vector == 30;
	}

	/*
	 * One stub per vector: an error code of 0 where the CPU pushes none, the vector, then the entry function. With
	 * control-flow integrity each starts with endbr64, which an interrupt's delivery needs under indirect branch tracking.
	 */
	static std::string vector_stubs(std::string_view symbol, bool cfi) {
		std::string text = "\t.text\n";
		for (int vector = 0; vector < 256; ++vector) {
			const bool paranoid = vector == 2 || vector == 8 || vector == 18;
			text += std::format("{}:\n{}{}\tpushq ${}\n\tjmp {}\n", assembly_name(std::format("{}.vector.{}", symbol, vector)), landing_pad(cfi, false),
				pushes_error_code(vector) ? "" : "\tpushq $0\n", vector, assembly_name(std::string(symbol) + (paranoid ? ".paranoid" : "")));
		}
		return text;
	}

	/*
	 * x86_64.return_to_user: the frame becomes the stack, its registers are popped, then swapgs and
	 * sysretq when rcx == rip, r11 == rflags and rip is canonical, otherwise swapgs and iretq.
	 */
	constexpr std::string_view RETURN_TO_USER_SYMBOL = "hemera.return_to_user";

	static std::string return_to_user_assembly() {
		std::string text = std::format("\t.text\n\t.p2align 4\n{}:\n\tmovq %rdi, %rsp\n", RETURN_TO_USER_SYMBOL);
		text += std::format("\tmovq {}(%rsp), %rax\n\tcmpq {}(%rsp), %rax\n\tjne 1f\n", FRAME_RIP, FRAME_RCX);
		text += std::format("\tmovq {}(%rsp), %rax\n\tcmpq {}(%rsp), %rax\n\tjne 1f\n", FRAME_RFLAGS, FRAME_R11);
		text += std::format("\tmovq {0}(%rsp), %rax\n\tshlq $16, %rax\n\tsarq $16, %rax\n\tcmpq {0}(%rsp), %rax\n\tjne 1f\n", FRAME_RIP);
		text += pop_registers();
		text += std::format("\tswapgs\n\tmovq {}(%rsp), %rsp\n\tsysretq\n1:\n", VECTOR_TO_RSP);
		text += pop_registers();
		text += "\taddq $16, %rsp\n\tswapgs\n\tiretq\n";
		return text;
	}

	/*
	 * On AArch64 (base/intrinsics/aarch64's RegisterFrame): x0 to x30, then sp_el0, elr, spsr, esr, far and
	 * the vector, in a 304-byte frame, which keeps the stack pointer 16-byte aligned.
	 */
	constexpr int AARCH64_FRAME_SIZE = 304;
	constexpr int AARCH64_FRAME_SP_EL0 = 248;
	constexpr int AARCH64_FRAME_ELR = 256;
	constexpr int AARCH64_FRAME_ESR = 272;
	constexpr int AARCH64_FRAME_VECTOR = 288;

	// x2 to x30 from the frame at base, which x0 and x1 aren't, being where they're loaded from last.
	static std::string aarch64_load_registers(std::string_view base) {
		std::string text;
		for (int i = 2; i < 30; i += 2) {
			text += std::format("\tldp x{}, x{}, [{}, #{}]\n", i, i + 1, base, i * 8);
		}
		return text + std::format("\tldr x30, [{}, #240]\n", base);
	}

	/*
	 * An AArch64 entry function's code, which a vector table entry jumps to with the frame's room made, x0
	 * and x1 in it, and the entry's index in x0: the rest of the frame, then the body with x29 cleared, so
	 * stack walks end here. A body that returns is followed by the frame put back and eret, with a barrier
	 * after it so nothing runs on past it speculatively.
	 */
	static std::string entry_assembly_aarch64(std::string_view symbol, std::string_view body, bool returns) {
		std::string text = std::format("\t.text\n\t.p2align 4\n{}:\n", assembly_name(symbol));
		for (int i = 2; i < 30; i += 2) {
			text += std::format("\tstp x{}, x{}, [sp, #{}]\n", i, i + 1, i * 8);
		}
		text += std::format("\tmrs x1, sp_el0\n\tstp x30, x1, [sp, #240]\n");
		text += std::format("\tmrs x1, elr_el1\n\tmrs x2, spsr_el1\n\tstp x1, x2, [sp, #{}]\n", AARCH64_FRAME_ELR);
		text += std::format("\tmrs x1, esr_el1\n\tmrs x2, far_el1\n\tstp x1, x2, [sp, #{}]\n", AARCH64_FRAME_ESR);
		text += std::format("\tstr x0, [sp, #{}]\n", AARCH64_FRAME_VECTOR);
		text += std::format("\tmov x29, xzr\n\tmov x30, xzr\n\tmov x0, sp\n\tbl {}\n", assembly_name(body));
		if (!returns) {
			return text + "\tbrk #1\n";
		}
		text += std::format("\tldp x1, x2, [sp, #{}]\n\tmsr elr_el1, x1\n\tmsr spsr_el1, x2\n", AARCH64_FRAME_ELR);
		text += std::format("\tldr x1, [sp, #{}]\n\tmsr sp_el0, x1\n", AARCH64_FRAME_SP_EL0);
		text += aarch64_load_registers("sp");
		text += std::format("\tldp x0, x1, [sp]\n\tadd sp, sp, #{}\n\teret\n\tdsb nsh\n\tisb\n", AARCH64_FRAME_SIZE);
		return text;
	}

	/*
	 * aarch64.vector_table(handler): 16 entries of 128 bytes, 2 KiB-aligned, each making the frame's room,
	 * saving x0 and x1, and jumping to handler's code with its index in x0.
	 */
	static std::string vector_table_aarch64(std::string_view symbol) {
		std::string text = std::format("\t.text\n\t.p2align 11\n{}:\n", assembly_name(std::string(symbol) + ".vector_table"));
		for (int index = 0; index < 16; ++index) {
			text += std::format("\t.p2align 7\n\tsub sp, sp, #{}\n\tstp x0, x1, [sp]\n\tmov x0, #{}\n\tb {}\n",
				AARCH64_FRAME_SIZE, index, assembly_name(symbol));
		}
		return text;
	}

	// aarch64.return_to_user(frame, kernel_stack): SP_EL1, selected, then every register, then eret.
	static std::string return_to_user_assembly_aarch64() {
		std::string text = std::format("\t.text\n\t.p2align 4\n{}:\n\tmsr spsel, #1\n\tmov sp, x1\n", RETURN_TO_USER_SYMBOL);
		text += std::format("\tldp x1, x2, [x0, #{}]\n\tmsr elr_el1, x1\n\tmsr spsr_el1, x2\n", AARCH64_FRAME_ELR);
		text += std::format("\tldr x1, [x0, #{}]\n\tmsr sp_el0, x1\n", AARCH64_FRAME_SP_EL0);
		text += aarch64_load_registers("x0");
		text += "\tldp x0, x1, [x0]\n\teret\n\tdsb nsh\n\tisb\n";
		return text;
	}

	/*
	 * On RISC-V (base/intrinsics/riscv64's RegisterFrame): x0 to x31, then sepc, sstatus, scause and stval, in a 288-byte
	 * frame, which keeps the stack pointer 16-byte aligned. sscratch is the hart's TrapScratch in user mode and 0 in
	 * supervisor mode, so the entry knows which stack to build the frame on.
	 */
	constexpr int RISCV64_FRAME_SIZE = 288;
	constexpr int RISCV64_FRAME_SEPC = 256;
	constexpr int RISCV64_FRAME_SSTATUS = 264;
	constexpr int RISCV64_FRAME_SCAUSE = 272;
	constexpr int RISCV64_FRAME_STVAL = 280;
	/*
	 * sstatus's SUM and SDT, bits 18 and 24, as lui's upper immediate, which the entry clears: SUM so the kernel doesn't
	 * reach user memory unless it means to, and SDT (Ssdbltrp), which a trap sets where the firmware turned double-trap
	 * detection on, so a trap the kernel takes after isn't a double trap to machine mode; without Ssdbltrp the bit is
	 * WPRI, read as 0 and kept so
	 */
	constexpr int RISCV64_SSTATUS_SUM_UPPER = 0x1040;
	constexpr int RISCV64_SSTATUS_SPP = 0x100;
	// riscv64.TrapScratch's kernel_shadow_stack and user_shadow_stack, after kernel_stack and user_sp
	constexpr int RISCV64_SCRATCH_KERNEL_SHADOW = 16;
	constexpr int RISCV64_SCRATCH_USER_SHADOW = 24;

	// x1 and x3 to x31 but those in skip, to or from the frame at base.
	static std::string riscv64_registers(std::string_view operation, std::string_view base, std::initializer_list<int> skip) {
		std::string text;
		for (int i = 1; i < 32; ++i) {
			if (i == 2 || std::find(skip.begin(), skip.end(), i) != skip.end()) {
				continue;
			}
			text += std::format("\t{} x{}, {}({})\n", operation, i, i * 8, base);
		}
		return text;
	}

	/*
	 * A RISC-V entry function's code, which stvec points at directly. tp and sscratch are swapped: from user mode tp is
	 * then the TrapScratch, whose kernel_stack the frame goes on, user mode's stack pointer kept in it for a moment; from
	 * supervisor mode it's 0, and the frame goes below the interrupted stack pointer, tp put back. Every register goes in
	 * the frame, the interrupted tp from sscratch, which is cleared, then sepc, sstatus, scause and stval; SUM and SDT are
	 * cleared, s0 and ra too, so stack walks end here, and the body is called with the frame. Until sscratch is cleared,
	 * a trap would take it as the TrapScratch, which from user mode is user mode's tp: nothing before that may fault, as
	 * nothing does, its stores only to the TrapScratch and the kernel stack's top, always mapped. A body that returns is
	 * followed by sepc and sstatus restored, sscratch set back to tp when returning to user mode, every register, and sret.
	 * From user mode, where the TrapScratch has a kernel_shadow_stack, user mode's ssp is kept in its user_shadow_stack
	 * and ssp starts from the kernel's, and returning to user mode puts user mode's back; ssp is named by its number, as
	 * the assembler isn't given Zicfiss, and isn't touched without a kernel shadow stack, where it may not exist.
	 */
	static std::string entry_assembly_riscv64(std::string_view symbol, std::string_view body, bool returns) {
		std::string text = std::format("\t.text\n\t.p2align 2\n{}:\n", assembly_name(symbol));
		text += "\tcsrrw tp, sscratch, tp\n\tbeqz tp, 1f\n";
		text += std::format("\tsd sp, 8(tp)\n\tld sp, 0(tp)\n\taddi sp, sp, -{0}\n\tsd t0, 40(sp)\n\tld t0, 8(tp)\n\tj 2f\n",
			RISCV64_FRAME_SIZE);
		text += std::format("1:\n\tcsrr tp, sscratch\n\taddi sp, sp, -{0}\n\tsd t0, 40(sp)\n\taddi t0, sp, {0}\n", RISCV64_FRAME_SIZE);
		text += "2:\n\tsd t0, 16(sp)\n\tcsrr t0, sscratch\n\tsd t0, 32(sp)\n\tcsrw sscratch, zero\n\tsd zero, 0(sp)\n";
		text += riscv64_registers("sd", "sp", { 4, 5 });
		text += std::format("\tcsrr t0, sepc\n\tsd t0, {}(sp)\n\tcsrr t0, sstatus\n\tsd t0, {}(sp)\n", RISCV64_FRAME_SEPC, RISCV64_FRAME_SSTATUS);
		text += std::format("\tcsrr t0, scause\n\tsd t0, {}(sp)\n\tcsrr t0, stval\n\tsd t0, {}(sp)\n", RISCV64_FRAME_SCAUSE, RISCV64_FRAME_STVAL);
		// From user mode, onto the kernel's shadow stack where there is one
		text += std::format("\tld t0, {}(sp)\n\tandi t0, t0, {:#x}\n\tbnez t0, 4f\n", RISCV64_FRAME_SSTATUS, RISCV64_SSTATUS_SPP);
		text += std::format("\tld t0, {}(tp)\n\tbeqz t0, 4f\n\tcsrr t1, 0x11\n\tsd t1, {}(tp)\n\tcsrw 0x11, t0\n4:\n",
			RISCV64_SCRATCH_KERNEL_SHADOW, RISCV64_SCRATCH_USER_SHADOW);
		text += std::format("\tlui t0, {:#x}\n\tcsrc sstatus, t0\n", RISCV64_SSTATUS_SUM_UPPER);
		text += std::format("\tli s0, 0\n\tli ra, 0\n\tmv a0, sp\n\tcall {}\n", assembly_name(body));
		if (!returns) {
			return text + "\tunimp\n";
		}
		text += std::format("\tld t0, {}(sp)\n\tcsrw sepc, t0\n\tld t0, {}(sp)\n\tcsrw sstatus, t0\n", RISCV64_FRAME_SEPC, RISCV64_FRAME_SSTATUS);
		text += std::format("\tandi t0, t0, {:#x}\n\tbnez t0, 3f\n\tcsrw sscratch, tp\n", RISCV64_SSTATUS_SPP);
		text += std::format("\tld t0, {}(tp)\n\tbeqz t0, 3f\n\tld t0, {}(tp)\n\tcsrw 0x11, t0\n3:\n", RISCV64_SCRATCH_KERNEL_SHADOW,
			RISCV64_SCRATCH_USER_SHADOW);
		text += riscv64_registers("ld", "sp", {});
		text += "\tld sp, 16(sp)\n\tsret\n";
		return text;
	}

	/*
	 * riscv64.return_to_user(frame, scratch): sscratch, user mode's ssp where scratch has a kernel shadow stack, sepc and
	 * sstatus, then every register, a0 last, then sret.
	 */
	static std::string return_to_user_assembly_riscv64() {
		std::string text = std::format("\t.text\n\t.p2align 2\n{}:\n\tcsrw sscratch, a1\n", RETURN_TO_USER_SYMBOL);
		text += std::format("\tld t0, {}(a1)\n\tbeqz t0, 1f\n\tld t0, {}(a1)\n\tcsrw 0x11, t0\n1:\n", RISCV64_SCRATCH_KERNEL_SHADOW,
			RISCV64_SCRATCH_USER_SHADOW);
		text += std::format("\tld t0, {}(a0)\n\tcsrw sepc, t0\n\tld t0, {}(a0)\n\tcsrw sstatus, t0\n", RISCV64_FRAME_SEPC, RISCV64_FRAME_SSTATUS);
		text += "\tld x2, 16(a0)\n";
		text += riscv64_registers("ld", "a0", { 10 });
		text += "\tld a0, 80(a0)\n\tsret\n";
		return text;
	}

	// A function defined in the module's assembly, declared so code can take its address or call it.
	static LLVM::LLVMFuncOp assembly_function(Generator& generator, const std::string& symbol, LLVM::LLVMFunctionType type) {
		if (auto existing = generator.module.lookupSymbol<LLVM::LLVMFuncOp>(symbol)) {
			return existing;
		}
		mlir::OpBuilder::InsertionGuard guard(generator.builder);
		generator.builder.setInsertionPointToEnd(generator.module.getBody());
		LLVM::LLVMFuncOp function = LLVM::LLVMFuncOp::create(generator.builder, generator.loc, symbol, type);
		// Defined in this object, so it's reached directly rather than through the GOT
		function.setDsoLocal(true);
		// Written for System V's registers, which Hemera's functions use on Windows too
		if (system_v_on_windows(*generator.options)) {
			function.setCConv(LLVM::cconv::CConv::X86_64_SysV);
		}
		return function;
	}

	static LLVM::LLVMFunctionType no_arguments(Generator& generator) {
		return LLVM::LLVMFunctionType::get(LLVM::LLVMVoidType::get(generator.context), llvm::ArrayRef<mlir::Type>{});
	}

	/*
	 * x86_64.entry_points(handler): the stubs for handler's vectors, and a table of their addresses,
	 * made once per handler.
	 */
	static mlir::Value entry_points_of(Generator& generator, const std::string& symbol) {
		auto iter = generator.entry_tables.find(symbol);
		LLVM::GlobalOp table;
		if (iter != generator.entry_tables.end()) {
			table = iter->second;
		}
		else {
			generator.module_assembly.push_back(vector_stubs(symbol, control_flow_integrity(*generator.options)));
			mlir::Type u64 = integer_type(generator, 8);
			mlir::Type type = LLVM::LLVMArrayType::get(u64, 256);
			std::vector<LLVM::LLVMFuncOp> stubs;
			for (int vector = 0; vector < 256; ++vector) {
				stubs.push_back(assembly_function(generator, std::format("{}.vector.{}", symbol, vector), no_arguments(generator)));
			}
			mlir::OpBuilder::InsertionGuard guard(generator.builder);
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			table = LLVM::GlobalOp::create(generator.builder, generator.loc, type, true, LLVM::Linkage::Internal,
				std::format("{}.entry_points", symbol), mlir::Attribute(), 8);
			generator.builder.setInsertionPointToStart(generator.builder.createBlock(&table.getInitializerRegion()));
			mlir::Value addresses = LLVM::UndefOp::create(generator.builder, generator.loc, type);
			for (int vector = 0; vector < 256; ++vector) {
				mlir::Value address = LLVM::PtrToIntOp::create(generator.builder, generator.loc, u64,
					LLVM::AddressOfOp::create(generator.builder, generator.loc, stubs[static_cast<size_t>(vector)]));
				addresses = insert(generator, addresses, address, { static_cast<int64_t>(vector) });
			}
			LLVM::ReturnOp::create(generator.builder, generator.loc, addresses);
			generator.entry_tables[symbol] = table;
		}
		return LLVM::AddressOfOp::create(generator.builder, generator.loc, table);
	}

	/*
	 * An entry function: its body, an ordinary function taking the frame, and the generated code around it,
	 * whose address the declaration's own symbol is. Code can't call it, only take its address.
	 */
	static LLVM::LLVMFuncOp entry_function_for(Generator& generator, Declaration* declaration, TypeInfoFunction const* type) {
		const bool exported = has_name_directive(declaration, "#export");
		const std::string symbol = exported ? export_symbol(declaration) : symbol_for(generator, declaration);
		const std::string body_symbol = symbol + ".body";
		generator.symbols.insert(symbol);
		generator.symbols.insert(body_symbol);
		LLVM::LLVMFuncOp address = assembly_function(generator, symbol, no_arguments(generator));
		LLVM::LLVMFuncOp body;
		{
			mlir::OpBuilder::InsertionGuard guard(generator.builder);
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			body = LLVM::LLVMFuncOp::create(generator.builder, generator.loc, body_symbol, function_type(generator, type, false));
			if (type->never_returns) {
				body.setPassthroughAttr(generator.builder.getArrayAttr({ generator.builder.getStringAttr("noreturn") }));
			}
		}
		std::string text = exported ? std::format("\t.globl {}\n", assembly_name(symbol)) : std::string();
		if (ArchType::aarch64 == generator.options->architecture) {
			if (has_convention(type, "syscall_entry")) {
				unsupported(generator, declaration->node,
					"#calling_convention(.syscall_entry) is x86-64's: on AArch64, svc reaches the .entry function in the vector table");
			}
			text += entry_assembly_aarch64(symbol, body_symbol, !type->never_returns);
		}
		else if (ArchType::riscv64 == generator.options->architecture) {
			if (has_convention(type, "syscall_entry")) {
				unsupported(generator, declaration->node,
					"#calling_convention(.syscall_entry) is x86-64's: on RISC-V, ecall reaches the .entry function stvec points at");
			}
			text += entry_assembly_riscv64(symbol, body_symbol, !type->never_returns);
		}
		else {
			text += has_convention(type, "syscall_entry") ? syscall_entry_assembly(symbol, body_symbol, control_flow_integrity(*generator.options))
				: entry_assembly(symbol, body_symbol, !type->never_returns);
		}
		generator.module_assembly.push_back(text);
		generator.functions[declaration] = address;
		generator.entry_bodies[declaration] = body;
		generator.pending.push_back(declaration);
		return address;
	}

	// ---------------------------------------------------------------------------------------------
	// Growing the stack (docs/calling_convention.md, Growing the Stack: morestack)

	constexpr std::string_view MORESTACK_SYMBOL = "hemera.morestack";
	// base/runtime/libraries.hsc's LIBRARY_MAGIC ("HEMERAI2") and LIBRARY_CONVENTION, which a record must match
	constexpr uint64_t LIBRARY_MAGIC = 0x32494152454d4548ULL;
	// 2: small tagged unions in registers, and #caller_location by pointer to a constant
	constexpr uint64_t LIBRARY_CONVENTION = 2;

	// A member's offset in one of base/runtime's structs.
	static bool runtime_offset(Generator& generator, std::string_view type_name, std::string_view member, size_t& offset);

	// One of base/runtime's integer constants, written as a literal, like STACK_GUARD :: 256.
	static bool runtime_integer(Generator& generator, std::string_view name, uint64_t& value);

	static LLVM::LLVMFuncOp function_for(Generator& generator, Declaration* declaration);

	// Where morestack finds what it changes in the carrier block and a segment's header.
	struct MorestackOffsets {
		size_t limit = 0;
		size_t segment = 0;
		size_t spare = 0;
		size_t cache = 0;
		size_t cache_count = 0;
		size_t current_fiber = 0;
		size_t scheduler_sp = 0;
		size_t native_stack_limit = 0;
		size_t native_sp = 0;
		size_t foreign_depth = 0;
		size_t segment_size = 0;
		size_t next_free = 0;
	};

	/*
	 * morestack: takes a segment for a function's body (the carrier's spare, or one from its cache),
	 * copies the stack parameters to it, and calls the body there; once it returns, switches back and
	 * keeps the segment as the carrier's spare. Until the body runs it only uses rax (the body),
	 * r10 and r11 (the sizes), and rbx and r12, which it saves; after, nothing a result is in.
	 *
	 * With no segment big enough, it allocates one with allocate (runtime.allocate_stack_segment) on
	 * the thread's native stack: below the scheduler on a fiber, below native_sp on a thread already
	 * on a segment, or where it is on a thread still on its native stack (or inside foreign code). It
	 * saves the arguments first, counts the allocating as foreign code, so nothing yields and foreign
	 * calls in it stay where they are, and traps without memory. allocate takes no context: the function being grown may not
	 * have one to give, since LLVM drops parameters an internal function doesn't use.
	 */
	static std::string morestack_assembly(const MorestackOffsets& o, uint64_t header_and_guard, const std::string& allocate, bool sse,
		bool cfi) {
		const size_t limit = o.limit, segment = o.segment, spare = o.spare, cache = o.cache, cache_count = o.cache_count;
		const size_t segment_size = o.segment_size, next_free = o.next_free;

		// Room for the frame, the parameters, the return address, alignment, and the guard
		const uint64_t extra = header_and_guard + 32;
		std::string text = std::format("\t.text\n\t.p2align 4\n{}:\n{}", assembly_name(MORESTACK_SYMBOL), landing_pad(cfi, false));
		text += "\tpushq %rbp\n\tmovq %rsp, %rbp\n";
		text += std::format("\tpushq {}(%r14)\n\tpushq {}(%r14)\n\tpushq %rbx\n\tpushq %r12\n", limit, segment);
		text += std::format("\tleaq {}(%r10,%r11), %rbx\n", extra);
		// The spare, if it's big enough, or the first cached segment, which must be
		text += std::format("\tmovq {}(%r14), %r12\n\ttestq %r12, %r12\n\tjz 1f\n", spare);
		text += std::format("\tmovl {}(%r12), %r10d\n\tcmpq %rbx, %r10\n\tjb 1f\n", segment_size);
		text += std::format("\tmovq $0, {}(%r14)\n\tjmp 3f\n", spare);
		text += std::format("1:\n\tmovq {}(%r14), %r12\n\ttestq %r12, %r12\n\tjz 9f\n", cache);
		text += std::format("\tmovl {}(%r12), %r10d\n\tcmpq %rbx, %r10\n\tjb 9f\n", segment_size);
		text += std::format("\tmovq {}(%r12), %r10\n\tmovq %r10, {}(%r14)\n\tdecl {}(%r14)\n", next_free, cache, cache_count);
		/*
		 * On it: the carrier's segment and limit, and the parameters at the top, 16-byte aligned. A
		 * thread leaving its native stack for the first time records where it was.
		 */
		text += std::format("3:\n\tcmpq $0, {}(%r14)\n\tjne 11f\n\tcmpq $0, {}(%r14)\n\tjne 11f\n", segment, o.current_fiber);
		text += std::format("\tmovq %rsp, {}(%r14)\n", o.native_sp);
		text += std::format("11:\n\tmovq %r12, {}(%r14)\n", segment);
		text += std::format("\tleaq {}(%r12), %r10\n\tmovq %r10, {}(%r14)\n", header_and_guard, limit);
		text += std::format("\tmovl {}(%r12), %ebx\n\taddq %r12, %rbx\n\tsubq %r11, %rbx\n\tandq $-16, %rbx\n", segment_size);
		text += "\txorl %r12d, %r12d\n2:\n\tcmpq %r11, %r12\n\tjae 4f\n";
		text += "\tmovq 32(%rbp,%r12), %r10\n\tmovq %r10, (%rbx,%r12)\n\taddq $8, %r12\n\tjmp 2b\n";
		text += "4:\n\tmovq %rbx, %r10\n\tmovq -24(%rbp), %rbx\n\tmovq -32(%rbp), %r12\n\tmovq %r10, %rsp\n";
		// Where a body on a new segment returns: stack walks leave this frame out, and .grow's too
		text += std::format("\tcallq *%rax\n{}:\n{}", assembly_name(MORESTACK_CONTINUE_SYMBOL), landing_pad(cfi, false));
		// Back: the segment just left is the spare now, and an older spare goes to the cache
		text += "\tleaq -16(%rbp), %rsp\n";
		text += std::format("\tmovq {}(%r14), %r10\n\tmovq {}(%r14), %r11\n\ttestq %r11, %r11\n\tjz 5f\n", segment, spare);
		text += std::format("\tmovq {}(%r14), %r9\n\tmovq %r9, {}(%r11)\n\tmovq %r11, {}(%r14)\n\tincl {}(%r14)\n",
			cache, next_free, cache, cache_count);
		text += std::format("5:\n\tmovq %r10, {}(%r14)\n", spare);
		text += std::format("\tpopq {}(%r14)\n\tpopq {}(%r14)\n\tpopq %rbp\n\tretq\n", segment, limit);
		// None big enough: one from allocate, on the native stack, with the arguments and the body kept there
		text += "9:\n\tmovq %rsp, %r12\n";
		text += std::format("\tcmpl $0, {}(%r14)\n\tjne 7f\n", o.foreign_depth);
		text += std::format("\tcmpq $0, {}(%r14)\n\tje 6f\n\tmovq {}(%r14), %rsp\n\tjmp 7f\n", o.current_fiber, o.scheduler_sp);
		text += std::format("6:\n\tcmpq $0, {}(%r14)\n\tje 7f\n\tmovq {}(%r14), %rsp\n", segment, o.native_sp);
		text += "7:\n\tandq $-16, %rsp\n";
		text += "\tpushq %rdi\n\tpushq %rsi\n\tpushq %rdx\n\tpushq %rcx\n\tpushq %r8\n\tpushq %r9\n\tpushq %rax\n\tpushq %r11\n";
		if (sse) {
			text += "\tsubq $128, %rsp\n";
			for (int i = 0; i < 8; ++i) {
				text += std::format("\tmovdqu %xmm{}, {}(%rsp)\n", i, i * 16);
			}
		}
		/*
		 * No limit while it allocates: a thread may already be at its native stack's limit, with the
		 * reserve below it (NATIVE_STACK_RESERVE) for code like this, which mustn't grow again
		 */
		text += std::format("\tpushq {}(%r14)\n\tpushq %r12\n\tmovq $0, {}(%r14)\n", limit, limit);
		text += std::format("\tincl {}(%r14)\n\tmovq %rbx, %rdi\n\tcallq {}\n\tmovq %rax, %r10\n\tdecl {}(%r14)\n",
			o.foreign_depth, assembly_name(allocate), o.foreign_depth);
		text += std::format("\tpopq %r12\n\tpopq {}(%r14)\n", limit);
		if (sse) {
			for (int i = 0; i < 8; ++i) {
				text += std::format("\tmovdqu {}(%rsp), %xmm{}\n", i * 16, i);
			}
			text += "\taddq $128, %rsp\n";
		}
		text += "\tpopq %r11\n\tpopq %rax\n\tpopq %r9\n\tpopq %r8\n\tpopq %rcx\n\tpopq %rdx\n\tpopq %rsi\n\tpopq %rdi\n";
		text += "\tmovq %r12, %rsp\n\ttestq %r10, %r10\n\tjz 8f\n\tmovq %r10, %r12\n\tjmp 3b\n";
		text += "8:\n\tud2\n";
		return text;
	}

	// A 64-bit constant into an AArch64 register, 16 bits at a time.
	static std::string aarch64_move(std::string_view reg, uint64_t value) {
		std::string text = std::format("\tmovz {}, #{}\n", reg, value & 0xffff);
		for (int shift = 16; shift < 64; shift += 16) {
			if ((value >> shift) & 0xffff) {
				text += std::format("\tmovk {}, #{}, lsl #{}\n", reg, (value >> shift) & 0xffff, shift);
			}
		}
		return text;
	}

	/*
	 * morestack on AArch64, the same as on x86-64. The function's check has built a frame record and
	 * passes the frame's size in x9, the stack parameters' size in x10 and the body in x11, and the
	 * parameters are just above that frame record. morestack's own frame keeps the carrier's limit
	 * and segment and x19 and x20, which it uses like rbx and r12; until the body runs it only changes
	 * x9 to x17 besides those, which no parameter is in, and after, nothing a result is in. Without
	 * memory it runs brk #1. With fp, it keeps q0 to q7 while allocating.
	 */
	static std::string morestack_assembly_aarch64(const MorestackOffsets& o, uint64_t header_and_guard, const std::string& allocate,
		bool fp, bool cfi) {

		const size_t limit = o.limit, segment = o.segment, spare = o.spare, cache = o.cache, cache_count = o.cache_count;
		const size_t segment_size = o.segment_size, next_free = o.next_free;
		const uint64_t extra = header_and_guard + 32;
		/*
		 * The frame record at the top, the carrier's limit and segment and x19 and x20 below it, so the stack pointer at
		 * entry is the frame pointer plus 16, as in every Hemera frame (docs/calling_convention.md, Resuming); with
		 * control-flow integrity the return address is signed with it.
		 */
		std::string text = std::format("\t.text\n\t.p2align 4\n{}:\n{}", assembly_name(MORESTACK_SYMBOL), cfi ? "\tpaciasp\n" : "");
		text += "\tstp x29, x30, [sp, #-16]!\n\tmov x29, sp\n\tsub sp, sp, #32\n";
		text += std::format("\tldr x12, [x28, #{}]\n\tldr x13, [x28, #{}]\n\tstp x12, x13, [x29, #-32]\n\tstp x19, x20, [x29, #-16]\n",
			limit, segment);
		text += aarch64_move("x19", extra) + "\tadd x19, x19, x9\n\tadd x19, x19, x10\n";
		// The spare, if it's big enough, or the first cached segment, which must be
		text += std::format("\tldr x20, [x28, #{}]\n\tcbz x20, 1f\n", spare);
		text += std::format("\tldr w12, [x20, #{}]\n\tcmp x12, x19\n\tb.lo 1f\n", segment_size);
		text += std::format("\tstr xzr, [x28, #{}]\n\tb 3f\n", spare);
		text += std::format("1:\n\tldr x20, [x28, #{}]\n\tcbz x20, 9f\n", cache);
		text += std::format("\tldr w12, [x20, #{}]\n\tcmp x12, x19\n\tb.lo 9f\n", segment_size);
		text += std::format("\tldr x12, [x20, #{}]\n\tstr x12, [x28, #{}]\n", next_free, cache);
		text += std::format("\tldr w12, [x28, #{0}]\n\tsub w12, w12, #1\n\tstr w12, [x28, #{0}]\n", cache_count);
		// On it, as on x86-64; the parameters are copied from above the function's frame record
		text += std::format("3:\n\tldr x12, [x28, #{}]\n\tcbnz x12, 11f\n\tldr x12, [x28, #{}]\n\tcbnz x12, 11f\n", segment, o.current_fiber);
		text += std::format("\tmov x12, sp\n\tstr x12, [x28, #{}]\n", o.native_sp);
		text += std::format("11:\n\tstr x20, [x28, #{}]\n", segment);
		text += aarch64_move("x12", header_and_guard) + std::format("\tadd x12, x12, x20\n\tstr x12, [x28, #{}]\n", limit);
		text += std::format("\tldr w13, [x20, #{}]\n\tadd x13, x13, x20\n\tsub x13, x13, x10\n\tand x13, x13, #-16\n", segment_size);
		text += "\tldr x14, [x29]\n\tadd x14, x14, #16\n\tmov x15, xzr\n2:\n\tcmp x15, x10\n\tb.hs 4f\n";
		text += "\tldr x12, [x14, x15]\n\tstr x12, [x13, x15]\n\tadd x15, x15, #8\n\tb 2b\n";
		text += "4:\n\tldp x19, x20, [x29, #-16]\n\tmov sp, x13\n";
		// Where a body on a new segment returns: stack walks leave this frame out, and the check's too
		text += std::format("\tblr x11\n{}:\n{}", assembly_name(MORESTACK_CONTINUE_SYMBOL), landing_pad(cfi, true, false));
		// Back: the segment just left is the spare now, and an older spare goes to the cache
		text += "\tsub sp, x29, #32\n";
		text += std::format("\tldr x12, [x28, #{}]\n\tldr x13, [x28, #{}]\n\tcbz x13, 5f\n", segment, spare);
		text += std::format("\tldr x14, [x28, #{}]\n\tstr x14, [x13, #{}]\n\tstr x13, [x28, #{}]\n", cache, next_free, cache);
		text += std::format("\tldr w14, [x28, #{0}]\n\tadd w14, w14, #1\n\tstr w14, [x28, #{0}]\n", cache_count);
		text += std::format("5:\n\tstr x12, [x28, #{}]\n", spare);
		text += std::format("\tldp x12, x13, [x29, #-32]\n\tstr x12, [x28, #{}]\n\tstr x13, [x28, #{}]\n", limit, segment);
		text += std::format("\tmov sp, x29\n\tldp x29, x30, [sp], #16\n{}\tret\n", cfi ? "\tautiasp\n" : "");
		// None big enough: one from allocate, on the native stack, with the arguments and the body kept there
		text += "9:\n\tmov x20, sp\n\tmov x12, sp\n";
		text += std::format("\tldr w13, [x28, #{}]\n\tcbnz w13, 7f\n", o.foreign_depth);
		text += std::format("\tldr x13, [x28, #{}]\n\tcbz x13, 6f\n\tldr x12, [x28, #{}]\n\tb 7f\n", o.current_fiber, o.scheduler_sp);
		text += std::format("6:\n\tldr x13, [x28, #{}]\n\tcbz x13, 7f\n\tldr x12, [x28, #{}]\n", segment, o.native_sp);
		text += "7:\n\tand sp, x12, #-16\n";
		text += "\tsub sp, sp, #96\n\tstp x0, x1, [sp]\n\tstp x2, x3, [sp, #16]\n\tstp x4, x5, [sp, #32]\n\tstp x6, x7, [sp, #48]\n";
		text += "\tstp x8, x10, [sp, #64]\n\tstr x11, [sp, #80]\n";
		if (fp) {
			text += "\tsub sp, sp, #128\n";
			for (int i = 0; i < 8; i += 2) {
				text += std::format("\tstp q{}, q{}, [sp, #{}]\n", i, i + 1, i * 16);
			}
		}
		// No limit while it allocates, as on x86-64
		text += std::format("\tldr x12, [x28, #{0}]\n\tstp x12, x20, [sp, #-16]!\n\tstr xzr, [x28, #{0}]\n", limit);
		text += std::format("\tldr w12, [x28, #{0}]\n\tadd w12, w12, #1\n\tstr w12, [x28, #{0}]\n", o.foreign_depth);
		text += std::format("\tmov x0, x19\n\tbl {}\n\tmov x12, x0\n", assembly_name(allocate));
		text += std::format("\tldr w13, [x28, #{0}]\n\tsub w13, w13, #1\n\tstr w13, [x28, #{0}]\n", o.foreign_depth);
		text += std::format("\tldp x13, x20, [sp], #16\n\tstr x13, [x28, #{}]\n", limit);
		if (fp) {
			for (int i = 0; i < 8; i += 2) {
				text += std::format("\tldp q{}, q{}, [sp, #{}]\n", i, i + 1, i * 16);
			}
			text += "\tadd sp, sp, #128\n";
		}
		text += "\tldp x0, x1, [sp]\n\tldp x2, x3, [sp, #16]\n\tldp x4, x5, [sp, #32]\n\tldp x6, x7, [sp, #48]\n";
		text += "\tldp x8, x10, [sp, #64]\n\tldr x11, [sp, #80]\n";
		text += "\tmov sp, x20\n\tcbz x12, 8f\n\tmov x20, x12\n\tb 3b\n";
		text += "8:\n\tbrk #1\n";
		return text;
	}

	/*
	 * RISC-V assembly's opening and closing around code using the D or V extension's registers, which the target has:
	 * module assembly is also read for its symbols with no extensions, so it names those it needs itself.
	 */
	static std::string riscv64_extensions_open(bool fp, bool vector) {
		if (!fp) {
			return "";
		}
		return vector ? "\t.option push\n\t.option arch, +d, +v\n" : "\t.option push\n\t.option arch, +d\n";
	}

	static std::string riscv64_extensions_close(bool fp) {
		return fp ? "\t.option pop\n" : "";
	}

	// Whether a target turns a feature on, "+name" among its comma-separated features.
	static bool feature_turned_on(std::string_view features, std::string_view name) {
		size_t start = 0;
		while (start <= features.size()) {
			const size_t end = std::min(features.find(',', start), features.size());
			const std::string_view feature = features.substr(start, end - start);
			if (feature.size() == name.size() + 1 && feature[0] == '+' && feature.substr(1) == name) {
				return true;
			}
			start = end + 1;
		}
		return false;
	}

	// Whether a target turns a feature off, "-name" among its comma-separated features.
	static bool feature_turned_off(std::string_view features, std::string_view name) {
		size_t start = 0;
		while (start <= features.size()) {
			const size_t end = std::min(features.find(',', start), features.size());
			const std::string_view feature = features.substr(start, end - start);
			if (feature.size() == name.size() + 1 && feature[0] == '-' && feature.substr(1) == name) {
				return true;
			}
			start = end + 1;
		}
		return false;
	}

	/*
	 * morestack on RISC-V, the same as on AArch64. The function's check has built a frame record (s0 the stack pointer
	 * at its entry, the return address at s0 - 8 and the caller's s0 at s0 - 16) and passes the frame's size in t3, the
	 * stack parameters' size in t4 and the body in t5; the parameters are at the function's s0, the stack pointer at its
	 * entry. morestack's own frame record is the same, and below it the carrier's limit and segment and s1 and s2,
	 * which it uses like x19 and x20; until the body runs it only changes t0, t1 and t6 besides those, which no
	 * parameter is in, and after, nothing a result is in. Without memory it runs ebreak. With fp, it keeps fa0 to fa7
	 * while allocating, and with vector, v8 to v23, where vector parameters are. With control-flow integrity it pushes
	 * its return onto the shadow stack and checks it before returning, as a function's own prologue and epilogue do,
	 * since it returns through the address in its frame record, which the resume loop also replaces and pushes.
	 */
	static std::string morestack_assembly_riscv64(const MorestackOffsets& o, uint64_t header_and_guard, const std::string& allocate,
		bool fp, bool vector, bool cfi, bool branch_to_pop) {

		const size_t limit = o.limit, segment = o.segment, spare = o.spare, cache = o.cache, cache_count = o.cache_count;
		const size_t segment_size = o.segment_size, next_free = o.next_free;
		const uint64_t extra = header_and_guard + 32;
		std::string text = std::format("\t.text\n{}\t.p2align 2\n{}:\n{}", riscv64_extensions_open(fp, vector), assembly_name(MORESTACK_SYMBOL),
			riscv64_landing_pad(cfi));
		if (cfi) {
			text += riscv64_shadow_stack("sspush ra");
		}
		text += "\taddi sp, sp, -48\n\tsd ra, 40(sp)\n\tsd s0, 32(sp)\n\taddi s0, sp, 48\n";
		// The carrier's limit at s0 - 48 and segment at s0 - 40, s1 and s2 at s0 - 32 and s0 - 24
		text += std::format("\tld t0, {}(s11)\n\tld t1, {}(s11)\n\tsd t0, 0(sp)\n\tsd t1, 8(sp)\n\tsd s1, 16(sp)\n\tsd s2, 24(sp)\n",
			limit, segment);
		text += std::format("\tli s1, {}\n\tadd s1, s1, t3\n\tadd s1, s1, t4\n", extra);
		// The spare, if it's big enough, or the first cached segment, which must be
		text += std::format("\tld s2, {}(s11)\n\tbeqz s2, 1f\n", spare);
		text += std::format("\tlwu t0, {}(s2)\n\tbltu t0, s1, 1f\n", segment_size);
		text += std::format("\tsd zero, {}(s11)\n\tj 3f\n", spare);
		text += std::format("1:\n\tld s2, {}(s11)\n\tbeqz s2, 9f\n", cache);
		text += std::format("\tlwu t0, {}(s2)\n\tbltu t0, s1, 9f\n", segment_size);
		text += std::format("\tld t0, {}(s2)\n\tsd t0, {}(s11)\n", next_free, cache);
		text += std::format("\tlw t0, {0}(s11)\n\taddi t0, t0, -1\n\tsw t0, {0}(s11)\n", cache_count);
		// On it, as on AArch64; the parameters are copied from the function's s0, which its record saved
		text += std::format("3:\n\tld t0, {}(s11)\n\tbnez t0, 11f\n\tld t0, {}(s11)\n\tbnez t0, 11f\n", segment, o.current_fiber);
		text += std::format("\tsd sp, {}(s11)\n", o.native_sp);
		text += std::format("11:\n\tsd s2, {}(s11)\n", segment);
		text += std::format("\tli t0, {}\n\tadd t0, t0, s2\n\tsd t0, {}(s11)\n", header_and_guard, limit);
		text += std::format("\tlwu t1, {}(s2)\n\tadd t1, t1, s2\n\tsub t1, t1, t4\n\tandi t1, t1, -16\n", segment_size);
		text += "\tld t6, -16(s0)\n\tli t0, 0\n2:\n\tbgeu t0, t4, 4f\n";
		text += "\tadd s1, t6, t0\n\tld s1, 0(s1)\n\tadd s2, t1, t0\n\tsd s1, 0(s2)\n\taddi t0, t0, 8\n\tj 2b\n";
		text += "4:\n\tld s1, -32(s0)\n\tld s2, -24(s0)\n\tmv sp, t1\n";
		// Where a body on a new segment returns: stack walks leave this frame out, and the check's too
		text += riscv64_call_landing(cfi, "jalr t5", MORESTACK_CONTINUE_SYMBOL);
		// Back: the segment just left is the spare now, and an older spare goes to the cache
		text += "\taddi sp, s0, -48\n";
		text += std::format("\tld t0, {}(s11)\n\tld t1, {}(s11)\n\tbeqz t1, 5f\n", segment, spare);
		text += std::format("\tld t6, {}(s11)\n\tsd t6, {}(t1)\n\tsd t1, {}(s11)\n", cache, next_free, cache);
		text += std::format("\tlw t6, {0}(s11)\n\taddi t6, t6, 1\n\tsw t6, {0}(s11)\n", cache_count);
		text += std::format("5:\n\tsd t0, {}(s11)\n", spare);
		text += std::format("\tld t0, 0(sp)\n\tld t1, 8(sp)\n\tsd t0, {}(s11)\n\tsd t1, {}(s11)\n", limit, segment);
		text += "\tld ra, 40(sp)\n\tld s0, 32(sp)\n\taddi sp, sp, 48\n";
		if (cfi) {
			text += riscv64_shadow_pop(branch_to_pop);
		}
		text += "\tret\n";
		// None big enough: one from allocate, on the native stack, with the arguments and the body kept there
		text += "9:\n\tmv s2, sp\n\tmv t0, sp\n";
		text += std::format("\tlw t1, {}(s11)\n\tbnez t1, 7f\n", o.foreign_depth);
		text += std::format("\tld t1, {}(s11)\n\tbeqz t1, 6f\n\tld t0, {}(s11)\n\tj 7f\n", o.current_fiber, o.scheduler_sp);
		text += std::format("6:\n\tld t1, {}(s11)\n\tbeqz t1, 7f\n\tld t0, {}(s11)\n", segment, o.native_sp);
		text += "7:\n\tandi sp, t0, -16\n";
		text += "\taddi sp, sp, -80\n\tsd a0, 0(sp)\n\tsd a1, 8(sp)\n\tsd a2, 16(sp)\n\tsd a3, 24(sp)\n\tsd a4, 32(sp)\n";
		text += "\tsd a5, 40(sp)\n\tsd a6, 48(sp)\n\tsd a7, 56(sp)\n\tsd t4, 64(sp)\n\tsd t5, 72(sp)\n";
		if (fp) {
			text += "\taddi sp, sp, -64\n";
			for (int i = 0; i < 8; ++i) {
				text += std::format("\tfsd fa{}, {}(sp)\n", i, i * 8);
			}
		}
		if (vector) {
			// Sixteen vector registers, each vlenb bytes: a multiple of 16, so the stack stays aligned
			text += "\tcsrr t0, vlenb\n\tslli t0, t0, 4\n\tsub sp, sp, t0\n\tvs8r.v v8, (sp)\n";
			text += "\tcsrr t0, vlenb\n\tslli t0, t0, 3\n\tadd t0, sp, t0\n\tvs8r.v v16, (t0)\n";
		}
		// No limit while it allocates, as on x86-64
		text += std::format("\tld t0, {0}(s11)\n\taddi sp, sp, -16\n\tsd t0, 0(sp)\n\tsd s2, 8(sp)\n\tsd zero, {0}(s11)\n", limit);
		text += std::format("\tlw t0, {0}(s11)\n\taddi t0, t0, 1\n\tsw t0, {0}(s11)\n", o.foreign_depth);
		text += std::format("\tmv a0, s1\n\tcall {}\n\tmv s1, a0\n", assembly_name(allocate));
		text += std::format("\tlw t0, {0}(s11)\n\taddi t0, t0, -1\n\tsw t0, {0}(s11)\n", o.foreign_depth);
		text += std::format("\tld t0, 0(sp)\n\tld s2, 8(sp)\n\taddi sp, sp, 16\n\tsd t0, {}(s11)\n", limit);
		if (vector) {
			text += "\tvl8r.v v8, (sp)\n\tcsrr t0, vlenb\n\tslli t0, t0, 3\n\tadd t0, sp, t0\n\tvl8r.v v16, (t0)\n";
			text += "\tcsrr t0, vlenb\n\tslli t0, t0, 4\n\tadd sp, sp, t0\n";
		}
		if (fp) {
			for (int i = 0; i < 8; ++i) {
				text += std::format("\tfld fa{}, {}(sp)\n", i, i * 8);
			}
			text += "\taddi sp, sp, 64\n";
		}
		text += "\tld a0, 0(sp)\n\tld a1, 8(sp)\n\tld a2, 16(sp)\n\tld a3, 24(sp)\n\tld a4, 32(sp)\n";
		text += "\tld a5, 40(sp)\n\tld a6, 48(sp)\n\tld a7, 56(sp)\n\tld t4, 64(sp)\n\tld t5, 72(sp)\n";
		text += "\tmv sp, s2\n\tbeqz s1, 8f\n\tmv s2, s1\n\tj 3b\n";
		text += "8:\n\tebreak\n";
		return text + riscv64_extensions_close(fp);
	}

	/*
	 * Whether functions can call morestack: on x86-64 targets, with morestack made once. Reports why
	 * not, the first time.
	 */
	static bool morestack_ready(Generator& generator, Declaration* where) {
		if (generator.module.lookupSymbol<LLVM::LLVMFuncOp>(MORESTACK_SYMBOL)) {
			return true;
		}
		const bool aarch64 = ArchType::aarch64 == generator.options->architecture;
		const bool riscv64 = ArchType::riscv64 == generator.options->architecture;
		if (ArchType::x86_64 != generator.options->architecture && !aarch64 && !riscv64) {
			return false;
		}
		MorestackOffsets o;
		uint64_t guard = 0;
		Declaration* header = base_declaration_named(generator, "runtime", "StackSegment");
		Declaration* allocate = base_declaration_named(generator, "runtime", "allocate_stack_segment");
		const bool found = runtime_offset(generator, "CarrierBlock", "stack_limit", o.limit)
			&& runtime_offset(generator, "CarrierBlock", "stack_segment", o.segment)
			&& runtime_offset(generator, "CarrierBlock", "spare_segment", o.spare)
			&& runtime_offset(generator, "CarrierBlock", "segment_cache", o.cache)
			&& runtime_offset(generator, "CarrierBlock", "segment_cache_count", o.cache_count)
			&& runtime_offset(generator, "CarrierBlock", "current_fiber", o.current_fiber)
			&& runtime_offset(generator, "CarrierBlock", "scheduler_sp", o.scheduler_sp)
			&& runtime_offset(generator, "CarrierBlock", "native_stack_limit", o.native_stack_limit)
			&& runtime_offset(generator, "CarrierBlock", "native_sp", o.native_sp)
			&& runtime_offset(generator, "CarrierBlock", "foreign_depth", o.foreign_depth)
			&& runtime_offset(generator, "StackSegment", "size", o.segment_size)
			&& runtime_offset(generator, "StackSegment", "next_free", o.next_free)
			&& runtime_integer(generator, "STACK_GUARD", guard) && header != nullptr && header->type_value != nullptr
			&& allocate != nullptr;
		if (!found) {
			unsupported(generator, where != nullptr ? where->node : nullptr, "base/runtime's stack segments aren't what the compiler expects");
			return false;
		}
		// Declared first, so the allocating function, which grows like any other, finds morestack made
		assembly_function(generator, std::string(MORESTACK_SYMBOL), no_arguments(generator));
		assembly_function(generator, MORESTACK_CONTINUE_SYMBOL, no_arguments(generator));
		// Only the assembly calls it, which LLVM doesn't count as a use, so it's kept by being external
		LLVM::LLVMFuncOp allocate_function = function_for(generator, allocate);
		allocate_function.setLinkage(LLVM::Linkage::External);
		if (riscv64) {
			const std::string features = target_features(*generator.options);
			const bool fp = !feature_turned_off(features, "d") && !feature_turned_off(features, "f");
			const bool vector = fp && !feature_turned_off(features, "v") && features.find("+v") != std::string::npos;
			generator.module_assembly.push_back(morestack_assembly_riscv64(o, guard + header->type_value->size,
				allocate_function.getSymName().str(), fp, vector, control_flow_integrity(*generator.options),
				feature_turned_on(features, "branch-to-sspopchk")));
			return true;
		}
		if (aarch64) {
			const bool fp = generator.options->cpu_features.find("-fp-armv8") == std::string::npos;
			generator.module_assembly.push_back(morestack_assembly_aarch64(o, guard + header->type_value->size,
				allocate_function.getSymName().str(), fp, control_flow_integrity(*generator.options)));
			return true;
		}
		const bool sse = generator.options->cpu_features.find("-sse") == std::string::npos;
		generator.module_assembly.push_back(morestack_assembly(o, guard + header->type_value->size,
			allocate_function.getSymName().str(), sse, control_flow_integrity(*generator.options)));
		return true;
	}

	static mlir::Value assembly(Generator& generator, mlir::Type result, const std::vector<mlir::Value>& operands,
		std::string_view text, std::string_view constraints);
	static LLVM::GlobalOp process_state_global(Generator& generator);
	static LLVM::GlobalOp thread_carrier_global(Generator& generator);
	static bool hosted_mac(const Generator& generator);
	static void emit_if(Generator& generator, mlir::Value condition, const std::function<bool()>& then,
		const std::function<bool()>& otherwise);

	/*
	 * A callback's shim (is_callback), which foreign code calls with the platform's C convention:
	 * keeps foreign code's carrier register, loads the thread's carrier block from where the runtime
	 * keeps it (runtime.callback_carrier, run with a temporary one that counts a foreign call, since
	 * it makes some itself), and calls the body with the context the foreign call it's inside saved,
	 * or HOSTED_CONTEXT on a thread Hemera didn't start. The body runs where the shim was called:
	 * the native stack, which a foreign call from a fiber moved to, with foreign_depth still counting
	 * it, so nothing yields. Windows x64, Linux linking C, macOS, and SlopOS, whose runtime points each thread's
	 * thread pointer at a word holding its carrier block (runtime.register_carrier), so far.
	 */
	static const char* carrier_to_operand(const Generator& generator);
	static const char* operand_to_carrier(const Generator& generator);

	struct ForeignSignature;
	static std::vector<mlir::Value> raised_arguments(Generator& generator, TypeInfoFunction const* type, const ForeignSignature& signature,
		mlir::Block* entry);
	static void return_lowered(Generator& generator, TypeInfoFunction const* type, const ForeignSignature& signature, mlir::Block* entry,
		mlir::Value result);

	// by_value says how C passes the structs by value among its parameters and result; null when it has none.
	static void emit_callback_shim(Generator& generator, Declaration* declaration, LLVM::LLVMFuncOp shim, LLVM::LLVMFuncOp body,
		TypeInfoFunction const* type,
		const ForeignSignature* by_value) {

		Declaration* carrier_declaration = base_declaration_named(generator, "runtime", "CarrierBlock");
		Declaration* context_declaration = base_declaration_named(generator, "runtime", "Context");
		Declaration* hosted = base_declaration_named(generator, "runtime", "HOSTED_CONTEXT");
		Declaration* find_carrier = base_declaration_named(generator, "runtime", "callback_carrier");
		size_t foreign_depth = 0;
		size_t foreign_context = 0;
		const ArchType architecture = generator.options->architecture;
		// Linux linking C and macOS keep it in the thread-local hemera.thread_carrier
		const bool linux_c = (OSType::Linux == generator.options->os || hosted_mac(generator)) && generator.c_library
			&& (ArchType::x86_64 == architecture || ArchType::aarch64 == architecture || ArchType::riscv64 == architecture);
		const bool slop_os = OSType::SlopOS == generator.options->os
			&& (ArchType::x86_64 == architecture || ArchType::aarch64 == architecture || ArchType::riscv64 == architecture);
		if (!(system_v_on_windows(*generator.options) || linux_c || slop_os) || carrier_declaration == nullptr || context_declaration == nullptr || hosted == nullptr
			|| find_carrier == nullptr || carrier_declaration->type_value == nullptr || context_declaration->type_value == nullptr
			|| !runtime_offset(generator, "CarrierBlock", "foreign_depth", foreign_depth)
			|| !runtime_offset(generator, "CarrierBlock", "foreign_context", foreign_context)) {
			unsupported(generator, declaration->node,
				"callbacks from foreign code (.c functions with a context) are only made for Windows x64, Linux linking C, macOS and SlopOS, so far");
			return;
		}
		TypeInfo* carrier_type = carrier_declaration->type_value;
		TypeInfo* context_type = context_declaration->type_value;
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		mlir::OpBuilder::InsertionGuard guard(b);
		mlir::Block* entry = shim.addEntryBlock(b);
		b.setInsertionPointToEnd(entry);
		FunctionState state;
		state.entry = entry;
		FunctionState* outer = generator.state;
		generator.state = &state;
		mlir::Value callers = assembly(generator, integer_type(generator, 8), {}, carrier_to_operand(generator), "=r");
		mlir::Type pointer = pointer_type(generator);
		mlir::Value found = make_raw_slot(generator, pointer, 8);
		LLVM::StoreOp::create(b, l, zero_of(generator, pointer), found);
		/*
		 * A slot below 64 is also in the thread environment block, at gs:[0x1480 + 8 * slot] on x64: one
		 * load, which is null on a thread that has never run Hemera code
		 */
		LLVM::GlobalOp process = process_state_global(generator);
		size_t carrier_slot = 0;
		if (linux_c) {
			// Linux: the thread-local slot, null on a thread that has never run Hemera code
			LLVM::StoreOp::create(b, l, LLVM::LoadOp::create(b, l, pointer, LLVM::AddressOfOp::create(b, l, thread_carrier_global(generator))),
				found);
		}
		else if (slop_os) {
			/*
			 * SlopOS: the word the thread pointer points at, as the runtime set it for every thread it started; 0 with
			 * no thread pointer, where AArch64 and RISC-V can tell, and on x86-64 every thread has one
			 */
			const char* read = ArchType::x86_64 == architecture ? "movq %fs:0, $0"
				: ArchType::aarch64 == architecture ? "mrs $0, tpidr_el0\n\tcbz $0, 1f\n\tldr $0, [$0]\n1:"
				: "mv $0, zero\n\tbeqz tp, 1f\n\tld $0, 0(tp)\n1:";
			LLVM::StoreOp::create(b, l, assembly(generator, pointer, {}, read, "=&r"), found);
		}
		else if (process && runtime_offset(generator, "ProcessState", "carrier_slot", carrier_slot)) {
			mlir::Type i32 = integer_type(generator, 4);
			mlir::Value stored = LLVM::LoadOp::create(b, l, i32,
				offset_address(generator, LLVM::AddressOfOp::create(b, l, process), carrier_slot));
			mlir::Value index = LLVM::SubOp::create(b, l, stored, constant_int(generator, i32, 1));
			mlir::Value fixed = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::ult, index, constant_int(generator, i32, 64));
			emit_if(generator, fixed, [&]() {
				mlir::Value wide = LLVM::ZExtOp::create(b, l, integer_type(generator, 8), index);
				LLVM::StoreOp::create(b, l, assembly(generator, pointer, { wide }, "movq %gs:0x1480(,$1,8), $0", "=r,r"), found);
				return false;
			}, nullptr);
		}
		// Otherwise the runtime finds it, or makes it, with a temporary one loaded meanwhile
		mlir::Value missing = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, LLVM::LoadOp::create(b, l, pointer, found),
			zero_of(generator, pointer));
		emit_if(generator, missing, [&]() {
			mlir::Value temporary = make_slot(generator, carrier_type);
			store_zero(generator, carrier_type, temporary);
			LLVM::StoreOp::create(b, l, constant_int(generator, integer_type(generator, 4), 1), offset_address(generator, temporary, foreign_depth));
			assembly(generator, mlir::Type(), { temporary }, operand_to_carrier(generator), "r,~{memory}");
			LLVM::StoreOp::create(b, l, LLVM::CallOp::create(b, l, function_for(generator, find_carrier), mlir::ValueRange{}).getResult(), found);
			return false;
		}, nullptr);
		mlir::Value carrier = LLVM::LoadOp::create(b, l, pointer, found);
		assembly(generator, mlir::Type(), { carrier }, operand_to_carrier(generator), "r,~{memory}");
		// The context: the foreign call's, or HOSTED_CONTEXT
		mlir::Value fallback = make_slot(generator, context_type);
		store(generator, emit_constant_value(generator, hosted, context_type, nullptr), fallback);
		mlir::Value saved = LLVM::LoadOp::create(b, l, pointer_type(generator), offset_address(generator, carrier, foreign_context));
		mlir::Value none = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, saved, zero_of(generator, pointer_type(generator)));
		mlir::Value context = LLVM::SelectOp::create(b, l, none, fallback, saved);
		std::vector<mlir::Value> arguments{ context };
		if (by_value != nullptr) {
			const std::vector<mlir::Value> raised = raised_arguments(generator, type, *by_value, entry);
			arguments.insert(arguments.end(), raised.begin(), raised.end());
		}
		else {
			arguments.insert(arguments.end(), entry->getArguments().begin(), entry->getArguments().end());
		}
		auto call = LLVM::CallOp::create(b, l, body, arguments);
		assembly(generator, mlir::Type(), { callers }, operand_to_carrier(generator), "r,~{memory}");
		if (by_value != nullptr) {
			return_lowered(generator, type, *by_value, entry, type->output.empty() ? mlir::Value() : call.getResult());
		}
		else if (type->output.empty()) {
			LLVM::ReturnOp::create(b, l, mlir::ValueRange{});
		}
		else {
			LLVM::ReturnOp::create(b, l, call.getResult());
		}
		generator.state = outer;
	}

	// ---------------------------------------------------------------------------------------------
	// Foreign functions (docs/calling_convention.md, Calls to Foreign Code)

	// Where the shims find what they change in the carrier block.
	struct ForeignOffsets {
		size_t stack_limit = 0;
		size_t foreign_depth = 0;
		size_t current_fiber = 0;
		size_t scheduler_sp = 0;
		size_t native_stack_limit = 0;
		size_t stack_segment = 0;
		size_t native_sp = 0;
		// Where a call through a function value leaves the function for the shim (indirect_foreign_shim)
		size_t foreign_target = 0;
	};

	static bool runtime_offset(Generator& generator, std::string_view type_name, std::string_view member, size_t& offset);

	/*
	 * Each stack argument's offset from the shim's frame pointer, where its caller put it, and from
	 * the stack pointer, where the foreign function finds it: for Windows x64, the arguments after the
	 * first four, above the 32-byte shadow space; for System V, the integers after the first six and
	 * the floating-point values after the first eight, in order.
	 */
	static std::vector<std::pair<int64_t, int64_t>> foreign_stack_arguments(TypeInfoFunction const* type, bool windows) {
		std::vector<std::pair<int64_t, int64_t>> result;
		const int64_t shadow = windows ? 32 : 0;
		size_t integers = 0;
		size_t floats = 0;
		for (size_t i = 0; i < type->input.size(); ++i) {
			bool in_register = false;
			if (windows) {
				in_register = i < 4;
			}
			else if (is_float(type->input[i].type)) {
				in_register = floats++ < 8;
			}
			else {
				in_register = integers++ < 6;
			}
			if (!in_register) {
				const int64_t slot = static_cast<int64_t>(result.size()) * 8;
				result.emplace_back(16 + shadow + slot, shadow + slot);
			}
		}
		return result;
	}

	/*
	 * A foreign function's shim, which Hemera code calls with the platform's C convention: counts the
	 * foreign call in the carrier block, moves to the thread's native stack if it's on a fiber (just
	 * below where the scheduler's stack pointer stopped, with the native stack's limit), copies the
	 * stack arguments there, and calls the function. Then it puts everything back. Its frame chains
	 * like any other, and until the call it only uses r11, besides rbx and r12, which it saves, leaving
	 * al the count of vector registers a call to a variadic function passes for System V; after,
	 * nothing a result is in.
	 */
	static std::string foreign_shim_assembly(const std::string& shim, const std::string& symbol, const ForeignOffsets& o,
		const std::vector<std::pair<int64_t, int64_t>>& stack_arguments, bool windows, bool cfi) {

		const int64_t area = ((windows ? 32 : 0) + static_cast<int64_t>(stack_arguments.size()) * 8 + 15) & ~int64_t{ 15 };
		std::string text = std::format("\t.text\n\t.p2align 4\n{}:\n{}", assembly_name(shim), landing_pad(cfi, false));
		text += "\tpushq %rbp\n\tmovq %rsp, %rbp\n\tpushq %rbx\n\tpushq %r12\n";
		text += std::format("\tincl {}(%r14)\n\tmovq {}(%r14), %r12\n\tmovq %rsp, %rbx\n", o.foreign_depth, o.stack_limit);
		// Already on the native stack, inside other foreign code or morestack's allocating: stay there
		text += std::format("\tcmpl $1, {}(%r14)\n\tjne 1f\n", o.foreign_depth);
		/*
		 * On a fiber: below the scheduler, whose stack is the thread's own. On a thread on a segment:
		 * below where it left its own stack.
		 */
		text += std::format("\tcmpq $0, {}(%r14)\n\tje 2f\n\tmovq {}(%r14), %rsp\n\tjmp 3f\n", o.current_fiber, o.scheduler_sp);
		text += std::format("2:\n\tcmpq $0, {}(%r14)\n\tje 1f\n\tmovq {}(%r14), %rsp\n", o.stack_segment, o.native_sp);
		text += "3:\n\tandq $-16, %rsp\n";
		text += std::format("\tmovq {}(%r14), %r11\n\tmovq %r11, {}(%r14)\n", o.native_stack_limit, o.stack_limit);
		text += "1:\n";
		if (area > 0) {
			text += std::format("\tsubq ${}, %rsp\n", area);
		}
		for (const auto& [from, to] : stack_arguments) {
			text += std::format("\tmovq {}(%rbp), %r11\n\tmovq %r11, {}(%rsp)\n", from, to);
		}
		// A function's symbol, or for a shim for function values (an empty symbol), the function left in the carrier block
		text += symbol.empty() ? std::format("\tcallq *{}(%r14)\n", o.foreign_target) : std::format("\tcallq {}\n", assembly_name(symbol));
		text += std::format("\tmovq %rbx, %rsp\n\tmovq %r12, {}(%r14)\n\tdecl {}(%r14)\n", o.stack_limit, o.foreign_depth);
		text += "\tpopq %r12\n\tpopq %rbx\n\tpopq %rbp\n\tretq\n";
		return text;
	}

	/*
	 * The same for AAPCS64: the integers after the first eight and the floating-point values after the
	 * first eight, each in an 8-byte slot, found above the shim's 32-byte frame. On Apple's systems, the
	 * variadic arguments too, those from variadic_after on (-1 for none), however many registers are left.
	 */
	static std::vector<std::pair<int64_t, int64_t>> foreign_stack_arguments_aarch64(TypeInfoFunction const* type, int32_t variadic_after,
		bool apple) {

		std::vector<std::pair<int64_t, int64_t>> result;
		size_t integers = 0;
		size_t floats = 0;
		for (size_t i = 0; i < type->input.size(); ++i) {
			const FunctionInput& input = type->input[i];
			const bool variadic = apple && variadic_after >= 0 && i >= static_cast<size_t>(variadic_after);
			const bool in_register = !variadic && (is_float(input.type) ? floats++ < 8 : integers++ < 8);
			if (!in_register) {
				const int64_t slot = static_cast<int64_t>(result.size()) * 8;
				result.emplace_back(32 + slot, slot);
			}
		}
		return result;
	}

	/*
	 * The shim on AArch64, the same as on x86-64: x19 and x20 in place of rbx and r12, and x9 for
	 * everything else, which no parameter or result is in.
	 */
	static std::string foreign_shim_assembly_aarch64(const std::string& shim, const std::string& symbol, const ForeignOffsets& o,
		const std::vector<std::pair<int64_t, int64_t>>& stack_arguments, bool cfi) {

		const int64_t area = (static_cast<int64_t>(stack_arguments.size()) * 8 + 15) & ~int64_t{ 15 };
		std::string text = std::format("\t.text\n\t.p2align 4\n{}:\n{}", assembly_name(shim), landing_pad(cfi, true));
		text += "\tstp x29, x30, [sp, #-32]!\n\tmov x29, sp\n\tstp x19, x20, [sp, #16]\n";
		text += std::format("\tldr w9, [x28, #{0}]\n\tadd w9, w9, #1\n\tstr w9, [x28, #{0}]\n", o.foreign_depth);
		text += std::format("\tldr x20, [x28, #{}]\n\tmov x19, sp\n", o.stack_limit);
		// Already on the native stack, inside other foreign code or morestack's allocating: stay there
		text += "\tcmp w9, #1\n\tb.ne 1f\n";
		text += std::format("\tldr x9, [x28, #{}]\n\tcbz x9, 2f\n\tldr x9, [x28, #{}]\n\tb 3f\n", o.current_fiber, o.scheduler_sp);
		text += std::format("2:\n\tldr x9, [x28, #{}]\n\tcbz x9, 1f\n\tldr x9, [x28, #{}]\n", o.stack_segment, o.native_sp);
		text += "3:\n\tand sp, x9, #-16\n";
		text += std::format("\tldr x9, [x28, #{}]\n\tstr x9, [x28, #{}]\n", o.native_stack_limit, o.stack_limit);
		text += "1:\n";
		if (area > 0) {
			text += std::format("\tsub sp, sp, #{}\n", area);
		}
		for (const auto& [from, to] : stack_arguments) {
			text += std::format("\tldr x9, [x29, #{}]\n\tstr x9, [sp, #{}]\n", from, to);
		}
		text += symbol.empty() ? std::format("\tldr x9, [x28, #{}]\n\tblr x9\n", o.foreign_target) : std::format("\tbl {}\n", assembly_name(symbol));
		text += std::format("\tmov sp, x19\n\tstr x20, [x28, #{}]\n", o.stack_limit);
		text += std::format("\tldr w9, [x28, #{0}]\n\tsub w9, w9, #1\n\tstr w9, [x28, #{0}]\n", o.foreign_depth);
		text += "\tldp x19, x20, [sp, #16]\n\tldp x29, x30, [sp], #32\n\tret\n";
		return text;
	}

	/*
	 * The same for RISC-V's LP64D: the integers in a0 to a7, the floating-point values in fa0 to fa7 and, once those
	 * are used, in what's left of a0 to a7, as C does; the rest each in an 8-byte slot, found at the shim's frame
	 * pointer, the stack pointer at its entry. A variadic argument, from variadic_after on (-1 for none), is passed as an
	 * integer would be, a floating-point one included.
	 */
	static std::vector<std::pair<int64_t, int64_t>> foreign_stack_arguments_riscv64(TypeInfoFunction const* type, int32_t variadic_after) {
		std::vector<std::pair<int64_t, int64_t>> result;
		size_t integers = 0;
		size_t floats = 0;
		for (size_t i = 0; i < type->input.size(); ++i) {
			const FunctionInput& input = type->input[i];
			const bool variadic = variadic_after >= 0 && i >= static_cast<size_t>(variadic_after);
			bool in_register = false;
			if (!variadic && is_float(input.type) && floats < 8) {
				++floats;
				in_register = true;
			}
			else if (integers < 8) {
				++integers;
				in_register = true;
			}
			if (!in_register) {
				const int64_t slot = static_cast<int64_t>(result.size()) * 8;
				result.emplace_back(slot, slot);
			}
		}
		return result;
	}

	/*
	 * The shim on RISC-V, the same as on AArch64: s1 and s2 in place of x19 and x20, and t0 and t1 for everything else,
	 * which no parameter or result is in.
	 */
	static std::string foreign_shim_assembly_riscv64(const std::string& shim, const std::string& symbol, const ForeignOffsets& o,
		const std::vector<std::pair<int64_t, int64_t>>& stack_arguments, bool cfi) {

		const int64_t area = (static_cast<int64_t>(stack_arguments.size()) * 8 + 15) & ~int64_t{ 15 };
		std::string text = std::format("\t.text\n\t.p2align 2\n{}:\n{}", assembly_name(shim), riscv64_landing_pad(cfi));
		text += "\taddi sp, sp, -32\n\tsd ra, 24(sp)\n\tsd s0, 16(sp)\n\taddi s0, sp, 32\n\tsd s1, 8(sp)\n\tsd s2, 0(sp)\n";
		text += std::format("\tlw t0, {0}(s11)\n\taddi t0, t0, 1\n\tsw t0, {0}(s11)\n", o.foreign_depth);
		text += std::format("\tld s2, {}(s11)\n\tmv s1, sp\n", o.stack_limit);
		// Already on the native stack, inside other foreign code or morestack's allocating: stay there
		text += "\tli t1, 1\n\tbne t0, t1, 1f\n";
		text += std::format("\tld t0, {}(s11)\n\tbeqz t0, 2f\n\tld t0, {}(s11)\n\tj 3f\n", o.current_fiber, o.scheduler_sp);
		text += std::format("2:\n\tld t0, {}(s11)\n\tbeqz t0, 1f\n\tld t0, {}(s11)\n", o.stack_segment, o.native_sp);
		text += "3:\n\tandi sp, t0, -16\n";
		text += std::format("\tld t0, {}(s11)\n\tsd t0, {}(s11)\n", o.native_stack_limit, o.stack_limit);
		text += "1:\n";
		if (area > 0) {
			text += std::format("\taddi sp, sp, -{}\n", area);
		}
		for (const auto& [from, to] : stack_arguments) {
			text += std::format("\tld t0, {}(s0)\n\tsd t0, {}(sp)\n", from, to);
		}
		text += symbol.empty() ? std::format("\tld t0, {}(s11)\n\tjalr t0\n", o.foreign_target) : std::format("\tcall {}\n", assembly_name(symbol));
		text += std::format("\tmv sp, s1\n\tsd s2, {}(s11)\n", o.stack_limit);
		text += std::format("\tlw t0, {0}(s11)\n\taddi t0, t0, -1\n\tsw t0, {0}(s11)\n", o.foreign_depth);
		text += "\tld s2, 0(sp)\n\tld s1, 8(sp)\n\tld s0, 16(sp)\n\tld ra, 24(sp)\n\taddi sp, sp, 32\n\tret\n";
		return text;
	}

	// Whether a value is a scalar C passes in one register: an integer, a float, a pointer, a boolean or an enum.
	static bool in_register(TypeInfo const* value) {
		TypeInfo const* held = base(value);
		// Pointers of every kind are one register: cstrings, function values, and optional pointers, null for None
		const bool pointer = held != nullptr && (TypeInfoVariant::POINTER == held->variant || TypeInfoVariant::FUNCTION == held->variant
			|| (TypeInfoVariant::STRING == held->variant && static_cast<TypeInfoString const*>(held)->is_raw)
			|| (TypeInfoVariant::UNION == held->variant && static_cast<TypeInfoUnion const*>(held)->null_is_none));
		return value != nullptr && value->size <= 8 && (is_float(value) || is_variant(value, TypeInfoVariant::INTEGER) || pointer
			|| is_variant(value, TypeInfoVariant::BOOLEAN) || is_variant(value, TypeInfoVariant::ENUM));
	}

	/*
	 * Whether a function C's convention calls can go through a shim: on x86-64, AArch64 and RISC-V, with parameters and a result
	 * that each fit a register, which the shim leaves where they are.
	 */
	static bool foreign_fits(Generator& generator, TypeInfoFunction const* type) {
		const ArchType architecture = generator.options->architecture;
		bool fits = (ArchType::x86_64 == architecture || ArchType::aarch64 == architecture || ArchType::riscv64 == architecture)
			&& type->output.size() <= 1 && (type->output.empty() || !is_variant(type->output[0].type, TypeInfoVariant::STRUCT));
		for (const FunctionInput& input : type->input) {
			fits = fits && !input.is_varargs && in_register(input.type);
		}
		return fits;
	}

	/*
	 * Structs to and from C by value (docs/directives.md, #foreign): a struct is lowered as the target's C convention
	 * lowers it, into the scalars it's passed in, a pointer to a copy, or a copy among the stack arguments, which the
	 * shim then leaves where they are or copies as it copies any other stack argument.
	 */

	// A scalar in a struct C is given or gives by value, at its offset from the struct's start.
	struct CScalar {
		size_t offset = 0;
		size_t size = 0;
		bool is_float = false;
	};

	/*
	 * Each scalar in a struct, at its offset from offset, through nested structs and fixed arrays, members of a
	 * #union overlapping. False if something in it isn't a scalar C has: what in_register takes, a float only of 4 or 8
	 * bytes, or a struct or fixed array of them.
	 */
	static bool c_scalars(TypeInfo const* type, size_t offset, std::vector<CScalar>& scalars) {
		TypeInfo const* held = base(type);
		if (held == nullptr) {
			return false;
		}
		if (TypeInfoVariant::STRUCT == held->variant) {
			for (const StructMember& member : static_cast<TypeInfoStruct const*>(held)->members) {
				if (!c_scalars(member.member_type, offset + member.offset, scalars)) {
					return false;
				}
			}
			return true;
		}
		if (TypeInfoVariant::ARRAY == held->variant) {
			auto array = static_cast<TypeInfoArray const*>(held);
			if (ArrayType::STATIC != array->array_type || array->element_type == nullptr) {
				return false;
			}
			for (size_t i = 0; i < array->count; ++i) {
				if (!c_scalars(array->element_type, offset + i * array->element_type->size, scalars)) {
					return false;
				}
			}
			return true;
		}
		if (!in_register(type) || (is_float(type) && type->size != 4 && type->size != 8)) {
			return false;
		}
		scalars.push_back(CScalar{ offset, type->size, is_float(type) });
		return true;
	}

	// How a value goes to or from C: as it is, as pieces of its bytes, through a pointer, or copied to the stack.
	enum class CPassing : uint8_t {
		// A scalar, in a register of its own, or a stack slot once they're used
		DIRECT,
		/*
		 * A struct, its bytes loaded as pieces, each at its offset as its type: a parameter's each in its own register,
		 * or one array filling consecutive ones; a result's in the registers C gives a struct of the pieces in
		 */
		PIECES,
		// A struct, a pointer to a copy: for a result, where the function writes it (sret)
		INDIRECT,
		// A struct, a copy among the stack arguments (byval)
		STACK,
	};

	struct CValue {
		CPassing passing = CPassing::DIRECT;
		std::vector<std::pair<size_t, mlir::Type>> pieces;
	};

	/*
	 * A #foreign function's parameters and result as the target's C convention passes them, and how many 8-byte slots
	 * its stack arguments take, at most, which the shim copies.
	 */
	struct ForeignSignature {
		std::vector<CValue> inputs;
		CValue output;
		size_t stack_slots = 0;
	};

	static bool is_struct_value(TypeInfo const* type) {
		return is_variant(type, TypeInfoVariant::STRUCT);
	}

	/*
	 * A struct's pieces for System V x86-64: each eightbyte an integer if anything in it is, else a float, or two
	 * floats as a double, which a vector register holds the same. False for its class MEMORY: more than 16 bytes, or a
	 * member not at a multiple of its size.
	 */
	static bool system_v_pieces(Generator& generator, TypeInfo const* type, const std::vector<CScalar>& scalars,
		std::vector<std::pair<size_t, mlir::Type>>& pieces, size_t& integers, size_t& floats) {

		if (type->size > 16) {
			return false;
		}
		enum class Class : uint8_t { NONE, SSE, INTEGER };
		Class classes[2] = { Class::NONE, Class::NONE };
		size_t ends[2] = { 0, 0 };
		bool doubles[2] = { false, false };
		for (const CScalar& scalar : scalars) {
			if (scalar.offset % scalar.size != 0) {
				return false;
			}
			const size_t eightbyte = scalar.offset / 8;
			if (!scalar.is_float) {
				classes[eightbyte] = Class::INTEGER;
			}
			else if (Class::NONE == classes[eightbyte]) {
				classes[eightbyte] = Class::SSE;
			}
			ends[eightbyte] = std::max(ends[eightbyte], scalar.offset + scalar.size - eightbyte * 8);
			doubles[eightbyte] = doubles[eightbyte] || scalar.size == 8;
		}
		integers = 0;
		floats = 0;
		for (size_t eightbyte = 0; eightbyte * 8 < type->size; ++eightbyte) {
			if (Class::INTEGER == classes[eightbyte]) {
				pieces.emplace_back(eightbyte * 8, integer_type(generator, 8));
				++integers;
			}
			else if (Class::SSE == classes[eightbyte]) {
				const bool single = !doubles[eightbyte] && ends[eightbyte] <= 4;
				pieces.emplace_back(eightbyte * 8, single ? mlir::Type(generator.builder.getF32Type()) : mlir::Type(generator.builder.getF64Type()));
				++floats;
			}
		}
		return !pieces.empty();
	}

	// Whether a type is a #union, or holds one, whose members share their bytes.
	static bool holds_union(TypeInfo const* type) {
		TypeInfo const* held = base(type);
		if (held != nullptr && TypeInfoVariant::ARRAY == held->variant) {
			return holds_union(static_cast<TypeInfoArray const*>(held)->element_type);
		}
		if (held == nullptr || TypeInfoVariant::STRUCT != held->variant) {
			return false;
		}
		auto structure = static_cast<TypeInfoStruct const*>(held);
		return structure->is_union || std::any_of(structure->members.begin(), structure->members.end(),
			[](const StructMember& member) { return holds_union(member.member_type); });
	}

	/*
	 * A struct's pieces for RISC-V's calling convention with floats in registers (LP64D): one or two floats, or a float
	 * and an integer, each in a register of its kind as itself, while there are enough of both; else its bytes in one
	 * or two integer registers, of which the last may go on the stack. False for one of more than 16 bytes, which goes
	 * through a pointer.
	 */
	static bool riscv_pieces(Generator& generator, TypeInfo const* type, const std::vector<CScalar>& scalars, size_t free_integers,
		size_t free_floats, std::vector<std::pair<size_t, mlir::Type>>& pieces, size_t& integers, size_t& floats) {

		if (type->size > 16) {
			return false;
		}
		floats = static_cast<size_t>(std::count_if(scalars.begin(), scalars.end(), [](const CScalar& scalar) { return scalar.is_float; }));
		integers = scalars.size() - floats;
		if (scalars.size() <= 2 && floats > 0 && floats <= free_floats && integers <= free_integers && !holds_union(type)
			&& target_abi(*generator.options) == "lp64d") {
			for (const CScalar& scalar : scalars) {
				pieces.emplace_back(scalar.offset, !scalar.is_float ? integer_type(generator, scalar.size)
					: scalar.size == 4 ? mlir::Type(generator.builder.getF32Type()) : mlir::Type(generator.builder.getF64Type()));
			}
			return true;
		}
		floats = 0;
		integers = (type->size + 7) / 8;
		for (size_t i = 0; i < integers; ++i) {
			pieces.emplace_back(i * 8, integer_type(generator, 8));
		}
		return true;
	}

	/*
	 * A function's parameters and result as the target's C convention passes them: Microsoft's x64 one on Windows and
	 * UEFI, System V's on other x86-64 systems, AAPCS64 on AArch64, and RISC-V's own. Empty, with why, for what isn't supported: a
	 * struct for another architecture, or with something in it C doesn't have, or a variadic function's.
	 */
	static std::string foreign_signature(Generator& generator, TypeInfoFunction const* type, ForeignSignature& signature) {
		const ArchType architecture = generator.options->architecture;
		const bool windows = OSType::Win32 == generator.options->os || OSType::UEFI == generator.options->os;
		const bool riscv = ArchType::riscv64 == architecture;
		if (ArchType::x86_64 != architecture && ArchType::aarch64 != architecture && !riscv) {
			return "a #foreign function can only take and give structs by value on x86-64, AArch64 and RISC-V, so far";
		}
		if (type->output.size() > 1) {
			return "a #foreign function gives at most one value, as C's do";
		}
		const std::string not_c = "a #foreign function can only take and give C's values: integers, floats, pointers, booleans, "
			"enums, and structs of them, with fixed arrays";
		// Registers used: integers and floats, or for Windows, positions
		size_t integers = 0;
		size_t floats = 0;
		const size_t most_integers = ArchType::aarch64 == architecture || riscv ? 8 : windows ? 4 : 6;
		// RISC-V code without floats in registers passes them as integers
		const size_t most_floats = ArchType::aarch64 == architecture ? 8 : riscv ? (target_abi(*generator.options) == "lp64d" ? 8 : 0) : windows ? 4 : 8;
		const auto scalar_slot = [&](bool is_float) {
			if (windows) {
				signature.stack_slots += integers++ < 4 ? 0 : 1;
			}
			else if (is_float && riscv && floats >= most_floats) {
				// Past its own registers, in an integer one
				signature.stack_slots += integers++ < most_integers ? 0 : 1;
			}
			else if (is_float) {
				signature.stack_slots += floats++ < most_floats ? 0 : 1;
			}
			else {
				signature.stack_slots += integers++ < most_integers ? 0 : 1;
			}
		};
		const auto hfa = [](TypeInfo const* value, const std::vector<CScalar>& scalars, size_t& size) {
			size = scalars.empty() ? 0 : scalars[0].size;
			for (const CScalar& scalar : scalars) {
				if (!scalar.is_float || scalar.size != size) {
					return false;
				}
			}
			return size != 0 && value->size % size == 0 && value->size / size >= 1 && value->size / size <= 4;
		};
		const auto floats_of = [&](size_t size, size_t count) {
			mlir::Type element = size == 4 ? mlir::Type(generator.builder.getF32Type()) : mlir::Type(generator.builder.getF64Type());
			return std::vector<mlir::Type>(count, element);
		};
		// The result first: a pointer to where it's written takes the first integer register, but on AArch64
		if (!type->output.empty() && is_struct_value(type->output[0].type)) {
			TypeInfo const* output = type->output[0].type;
			std::vector<CScalar> scalars;
			if (!c_scalars(output, 0, scalars) || scalars.empty()) {
				return not_c;
			}
			CValue& result = signature.output;
			size_t element = 0;
			size_t unused_integers = 0;
			size_t unused_floats = 0;
			if (windows) {
				const size_t size = output->size;
				if (size == 1 || size == 2 || size == 4 || size == 8) {
					result.passing = CPassing::PIECES;
					result.pieces.emplace_back(0, integer_type(generator, size));
				}
			}
			else if (ArchType::aarch64 == architecture) {
				if (hfa(output, scalars, element)) {
					result.passing = CPassing::PIECES;
					for (size_t i = 0; i < output->size / element; ++i) {
						result.pieces.emplace_back(i * element, floats_of(element, 1)[0]);
					}
				}
				else if (output->size <= 16) {
					result.passing = CPassing::PIECES;
					for (size_t offset = 0; offset < output->size; offset += 8) {
						result.pieces.emplace_back(offset, integer_type(generator, 8));
					}
				}
			}
			else if (riscv ? riscv_pieces(generator, output, scalars, 2, 2, result.pieces, unused_integers, unused_floats)
				: system_v_pieces(generator, output, scalars, result.pieces, unused_integers, unused_floats)) {
				result.passing = CPassing::PIECES;
			}
			if (CPassing::PIECES != result.passing) {
				result.pieces.clear();
				result.passing = CPassing::INDIRECT;
				if (ArchType::aarch64 != architecture) {
					scalar_slot(false);
				}
			}
		}
		for (const FunctionInput& input : type->input) {
			CValue value;
			if (input.is_varargs) {
				return "a #foreign function can't take Hemera's varargs; #variadic_after passes C's";
			}
			if (!is_struct_value(input.type)) {
				if (!in_register(input.type)) {
					return not_c;
				}
				scalar_slot(is_float(input.type));
				signature.inputs.push_back(value);
				continue;
			}
			std::vector<CScalar> scalars;
			if (!c_scalars(input.type, 0, scalars) || scalars.empty()) {
				return not_c;
			}
			const size_t size = input.type->size;
			size_t element = 0;
			if (windows) {
				// 1, 2, 4 or 8 bytes in an integer register, whatever's in it; anything else through a pointer to a copy
				if (size == 1 || size == 2 || size == 4 || size == 8) {
					value.passing = CPassing::PIECES;
					value.pieces.emplace_back(0, integer_type(generator, size));
				}
				else {
					value.passing = CPassing::INDIRECT;
				}
				scalar_slot(false);
			}
			else if (ArchType::aarch64 == architecture) {
				/*
				 * One to four floats of one size in as many consecutive vector registers, up to 16 bytes in one or two
				 * integer ones, or all on the stack once they don't fit, which uses up the rest; more through a pointer
				 */
				if (hfa(input.type, scalars, element)) {
					const size_t count = size / element;
					value.passing = CPassing::PIECES;
					value.pieces.emplace_back(0, LLVM::LLVMArrayType::get(floats_of(element, 1)[0], static_cast<unsigned>(count)));
					if (floats + count <= most_floats) {
						floats += count;
					}
					else {
						floats = most_floats;
						signature.stack_slots += (size + 7) / 8;
					}
				}
				else if (size <= 16) {
					const size_t count = (size + 7) / 8;
					value.passing = CPassing::PIECES;
					value.pieces.emplace_back(0, count == 1 ? integer_type(generator, 8)
						: mlir::Type(LLVM::LLVMArrayType::get(integer_type(generator, 8), static_cast<unsigned>(count))));
					if (integers + count <= most_integers) {
						integers += count;
					}
					else {
						integers = most_integers;
						signature.stack_slots += count;
					}
				}
				else {
					value.passing = CPassing::INDIRECT;
					scalar_slot(false);
				}
			}
			else if (riscv) {
				size_t needs_integers = 0;
				size_t needs_floats = 0;
				if (riscv_pieces(generator, input.type, scalars, most_integers - std::min(integers, most_integers),
					most_floats - std::min(floats, most_floats), value.pieces, needs_integers, needs_floats)) {
					value.passing = CPassing::PIECES;
					floats += needs_floats;
					for (size_t i = 0; i < needs_integers; ++i) {
						scalar_slot(false);
					}
				}
				else {
					value.passing = CPassing::INDIRECT;
					scalar_slot(false);
				}
			}
			else {
				// Its eightbytes in registers if they all fit, else it's copied to the stack, as are larger ones
				size_t needs_integers = 0;
				size_t needs_floats = 0;
				if (system_v_pieces(generator, input.type, scalars, value.pieces, needs_integers, needs_floats)
					&& integers + needs_integers <= most_integers && floats + needs_floats <= most_floats) {
					value.passing = CPassing::PIECES;
					integers += needs_integers;
					floats += needs_floats;
				}
				else {
					value.pieces.clear();
					value.passing = CPassing::STACK;
					signature.stack_slots += (size + 7) / 8;
				}
			}
			signature.inputs.push_back(value);
		}
		return std::string();
	}

	/*
	 * The type the shim of a function with a struct by value is called with, as C's convention lowers it: where its
	 * result is written first, if it's written; the pieces each struct is passed as, or a pointer to it.
	 */
	static LLVM::LLVMFunctionType lowered_foreign_type(Generator& generator, TypeInfoFunction const* type, const ForeignSignature& signature) {
		std::vector<mlir::Type> parameters;
		if (CPassing::INDIRECT == signature.output.passing) {
			parameters.push_back(pointer_type(generator));
		}
		for (size_t i = 0; i < type->input.size(); ++i) {
			const CValue& value = signature.inputs[i];
			if (CPassing::DIRECT == value.passing) {
				parameters.push_back(llvm_type(generator, type->input[i].type));
			}
			else if (CPassing::PIECES == value.passing) {
				for (const auto& [offset, piece] : value.pieces) {
					parameters.push_back(piece);
				}
			}
			else {
				parameters.push_back(pointer_type(generator));
			}
		}
		mlir::Type result = LLVM::LLVMVoidType::get(generator.context);
		if (CPassing::PIECES == signature.output.passing) {
			std::vector<mlir::Type> pieces;
			for (const auto& [offset, piece] : signature.output.pieces) {
				pieces.push_back(piece);
			}
			result = pieces.size() == 1 ? pieces[0] : LLVM::LLVMStructType::getLiteral(generator.context, pieces);
		}
		else if (CPassing::DIRECT == signature.output.passing && !type->output.empty()) {
			result = llvm_type(generator, type->output[0].type);
		}
		return LLVM::LLVMFunctionType::get(result, parameters);
	}

	/*
	 * What the lowered type's parameters are marked with, as C's convention has them, where its result is written and
	 * copies on the stack: mark is given each one's position, and an attribute's name and value.
	 */
	static void mark_lowered(Generator& generator, TypeInfoFunction const* type, const ForeignSignature& signature,
		const std::function<void(unsigned, llvm::StringRef, mlir::Attribute)>& mark) {

		unsigned position = 0;
		if (CPassing::INDIRECT == signature.output.passing) {
			mark(position++, LLVM::LLVMDialect::getStructRetAttrName(), mlir::TypeAttr::get(llvm_type(generator, type->output[0].type)));
		}
		for (size_t i = 0; i < type->input.size(); ++i) {
			const CValue& value = signature.inputs[i];
			if (CPassing::STACK == value.passing) {
				mark(position, LLVM::LLVMDialect::getByValAttrName(), mlir::TypeAttr::get(llvm_type(generator, type->input[i].type)));
				mark(position, LLVM::LLVMDialect::getAlignAttrName(),
					generator.builder.getI64IntegerAttr(static_cast<int64_t>(std::max<size_t>(type->input[i].type->alignment, 8))));
			}
			position += CPassing::PIECES == value.passing ? static_cast<unsigned>(value.pieces.size()) : 1;
		}
	}

	// Marks a function of the lowered type's parameters (mark_lowered).
	static void mark_lowered_parameters(Generator& generator, LLVM::LLVMFuncOp lowered, TypeInfoFunction const* type,
		const ForeignSignature& signature) {

		mark_lowered(generator, type, signature, [&](unsigned position, llvm::StringRef name, mlir::Attribute mark) {
			lowered.setArgAttr(position, name, mark);
		});
	}

	// Room on the stack for a struct, rounded up to whole 8-byte pieces, so a last piece doesn't go past it.
	static mlir::Value piece_slot(Generator& generator, TypeInfo const* type) {
		const size_t size = (type->size + 7) / 8 * 8;
		mlir::Value one = constant_int(generator, usize_type(generator), 1);
		return LLVM::AllocaOp::create(generator.builder, generator.loc, pointer_type(generator), LLVM::LLVMArrayType::get(
			integer_type(generator, 8), static_cast<unsigned>(size / 8)), one, static_cast<unsigned>(std::max<size_t>(type->alignment, 8)));
	}

	// Whether a function takes or gives a struct by value, which C's convention passes in its own way.
	static bool has_struct_by_value(TypeInfoFunction const* type) {
		const bool gives = std::any_of(type->output.begin(), type->output.end(),
			[](const FunctionOutput& output) { return is_struct_value(output.type); });
		return gives || std::any_of(type->input.begin(), type->input.end(),
			[](const FunctionInput& input) { return !input.is_varargs && is_struct_value(input.type); });
	}

	/*
	 * In a function C calls with structs by value, whose entry block takes them lowered (lowered_foreign_type): the
	 * arguments as type has them, each struct put back together.
	 */
	static std::vector<mlir::Value> raised_arguments(Generator& generator, TypeInfoFunction const* type, const ForeignSignature& signature,
		mlir::Block* entry) {

		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		std::vector<mlir::Value> arguments;
		unsigned position = CPassing::INDIRECT == signature.output.passing ? 1 : 0;
		for (size_t i = 0; i < type->input.size(); ++i) {
			const CValue& value = signature.inputs[i];
			if (CPassing::DIRECT == value.passing) {
				arguments.push_back(entry->getArgument(position++));
				continue;
			}
			// Where C left a copy, or the pieces it was in registers as
			mlir::Value at;
			if (CPassing::PIECES == value.passing) {
				at = piece_slot(generator, type->input[i].type);
				for (const auto& [offset, piece] : value.pieces) {
					LLVM::StoreOp::create(b, l, entry->getArgument(position++), offset_address(generator, at, offset));
				}
			}
			else {
				at = entry->getArgument(position++);
			}
			arguments.push_back(LLVM::LoadOp::create(b, l, llvm_type(generator, type->input[i].type), at));
		}
		return arguments;
	}

	// Returns result, null for none, from a function C calls with structs by value, as C's convention gives it back.
	static void return_lowered(Generator& generator, TypeInfoFunction const* type, const ForeignSignature& signature, mlir::Block* entry,
		mlir::Value result) {

		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		if (!result) {
			LLVM::ReturnOp::create(b, l, mlir::ValueRange{});
			return;
		}
		if (CPassing::DIRECT == signature.output.passing) {
			LLVM::ReturnOp::create(b, l, result);
			return;
		}
		if (CPassing::PIECES != signature.output.passing) {
			LLVM::StoreOp::create(b, l, result, entry->getArgument(0));
			LLVM::ReturnOp::create(b, l, mlir::ValueRange{});
			return;
		}
		mlir::Value at = piece_slot(generator, type->output[0].type);
		LLVM::StoreOp::create(b, l, result, at);
		std::vector<mlir::Value> pieces;
		std::vector<mlir::Type> types;
		for (const auto& [offset, piece] : signature.output.pieces) {
			pieces.push_back(LLVM::LoadOp::create(b, l, piece, offset_address(generator, at, offset)));
			types.push_back(piece);
		}
		if (pieces.size() == 1) {
			LLVM::ReturnOp::create(b, l, pieces[0]);
			return;
		}
		mlir::Value whole = LLVM::UndefOp::create(b, l, LLVM::LLVMStructType::getLiteral(generator.context, types));
		for (size_t i = 0; i < pieces.size(); ++i) {
			whole = LLVM::InsertValueOp::create(b, l, whole, pieces[i], llvm::ArrayRef<int64_t>{ static_cast<int64_t>(i) });
		}
		LLVM::ReturnOp::create(b, l, whole);
	}

	/*
	 * What C calls for a .c function without a context that takes or gives a struct by value: puts the structs back
	 * together, calls the function's body, and gives its result back as C's convention does. One with a context has its
	 * callback shim do the same.
	 */
	static void emit_by_value_entry(Generator& generator, LLVM::LLVMFuncOp entry_function, LLVM::LLVMFuncOp body,
		TypeInfoFunction const* type, const ForeignSignature& signature) {

		mlir::OpBuilder& b = generator.builder;
		mlir::OpBuilder::InsertionGuard guard(b);
		mlir::Block* entry = entry_function.addEntryBlock(b);
		b.setInsertionPointToEnd(entry);
		auto call = LLVM::CallOp::create(b, generator.loc, body, raised_arguments(generator, type, signature, entry));
		return_lowered(generator, type, signature, entry, type->output.empty() ? mlir::Value() : call.getResult());
	}

	/*
	 * The function Hemera code calls for a #foreign function with a struct by value, of the function's own type: it
	 * lowers each struct as signature says, calls the shim, and raises the result back into a struct. Inlined into
	 * each call, so the copies are in the caller's frame. With no shim, null, it's for calls through function values: it
	 * takes the address to call first.
	 */
	static LLVM::LLVMFuncOp foreign_by_value_call(Generator& generator, const std::string& name, TypeInfoFunction const* type,
		const ForeignSignature& signature, LLVM::LLVMFuncOp shim) {

		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		mlir::OpBuilder::InsertionGuard guard(b);
		b.setInsertionPointToEnd(generator.module.getBody());
		LLVM::LLVMFunctionType own_type = function_type(generator, type, false);
		const unsigned first = shim ? 0 : 1;
		if (!shim) {
			std::vector<mlir::Type> parameters{ pointer_type(generator) };
			parameters.insert(parameters.end(), own_type.getParams().begin(), own_type.getParams().end());
			own_type = LLVM::LLVMFunctionType::get(own_type.getReturnType(), parameters);
		}
		auto function = LLVM::LLVMFuncOp::create(b, l, name, own_type, LLVM::Linkage::Internal);
		function.setCConv(LLVM::cconv::CConv::C);
		function.setPassthroughAttr(b.getArrayAttr({ b.getStringAttr("alwaysinline") }));
		mlir::Block* body = function.addEntryBlock(b);
		b.setInsertionPointToEnd(body);
		std::vector<mlir::Value> operands;
		mlir::Value result_copy;
		if (!type->output.empty() && CPassing::DIRECT != signature.output.passing) {
			result_copy = piece_slot(generator, type->output[0].type);
			if (CPassing::INDIRECT == signature.output.passing) {
				operands.push_back(result_copy);
			}
		}
		for (size_t i = 0; i < type->input.size(); ++i) {
			const CValue& value = signature.inputs[i];
			mlir::Value argument = body->getArgument(static_cast<unsigned>(i) + first);
			if (CPassing::DIRECT == value.passing) {
				operands.push_back(argument);
				continue;
			}
			mlir::Value copy = piece_slot(generator, type->input[i].type);
			LLVM::StoreOp::create(b, l, argument, copy);
			if (CPassing::PIECES == value.passing) {
				for (const auto& [offset, piece] : value.pieces) {
					operands.push_back(LLVM::LoadOp::create(b, l, piece, offset_address(generator, copy, offset)));
				}
			}
			else {
				operands.push_back(copy);
			}
		}
		LLVM::CallOp call;
		if (shim) {
			call = LLVM::CallOp::create(b, l, shim, operands);
		}
		else {
			// What a function of the type would be marked with, on the call, as there's no function to have it
			std::vector<mlir::Attribute> marks(operands.size(), b.getDictionaryAttr({}));
			mark_lowered(generator, type, signature, [&](unsigned position, llvm::StringRef attribute, mlir::Attribute mark) {
				mlir::NamedAttrList marked(llvm::cast<mlir::DictionaryAttr>(marks[position]));
				marked.set(attribute, mark);
				marks[position] = marked.getDictionary(generator.context);
			});
			operands.insert(operands.begin(), body->getArgument(0));
			call = LLVM::CallOp::create(b, l, lowered_foreign_type(generator, type, signature), operands);
			call.setArgAttrsAttr(b.getArrayAttr(marks));
		}
		call.setCConv(LLVM::cconv::CConv::C);
		if (type->output.empty()) {
			LLVM::ReturnOp::create(b, l, mlir::ValueRange{});
			return function;
		}
		if (CPassing::DIRECT == signature.output.passing) {
			LLVM::ReturnOp::create(b, l, call.getResult());
			return function;
		}
		if (CPassing::PIECES == signature.output.passing) {
			const auto& pieces = signature.output.pieces;
			for (size_t i = 0; i < pieces.size(); ++i) {
				mlir::Value piece = pieces.size() == 1 ? call.getResult()
					: LLVM::ExtractValueOp::create(b, l, call.getResult(), llvm::ArrayRef<int64_t>{ static_cast<int64_t>(i) }).getResult();
				LLVM::StoreOp::create(b, l, piece, offset_address(generator, result_copy, pieces[i].first));
			}
		}
		LLVM::ReturnOp::create(b, l, LLVM::LoadOp::create(b, l, llvm_type(generator, type->output[0].type), result_copy).getResult());
		return function;
	}

	// Where the shims find what they use in the carrier block, false if base/runtime's isn't what the compiler expects.
	static bool foreign_offsets(Generator& generator, ForeignOffsets& offsets) {
		return runtime_offset(generator, "CarrierBlock", "stack_limit", offsets.stack_limit)
			&& runtime_offset(generator, "CarrierBlock", "foreign_depth", offsets.foreign_depth)
			&& runtime_offset(generator, "CarrierBlock", "current_fiber", offsets.current_fiber)
			&& runtime_offset(generator, "CarrierBlock", "scheduler_sp", offsets.scheduler_sp)
			&& runtime_offset(generator, "CarrierBlock", "native_stack_limit", offsets.native_stack_limit)
			&& runtime_offset(generator, "CarrierBlock", "stack_segment", offsets.stack_segment)
			&& runtime_offset(generator, "CarrierBlock", "native_sp", offsets.native_sp)
			&& runtime_offset(generator, "CarrierBlock", "foreign_target", offsets.foreign_target);
	}

	/*
	 * A shim's assembly, for the target's architecture: for symbol, or for function values when it's empty. Its
	 * parameters from variadic_after on, -1 for none, are a C variadic function's (docs/directives.md, #variadic_after).
	 */
	static std::string foreign_shim_for(Generator& generator, const std::string& shim, const std::string& symbol,
		const ForeignOffsets& offsets, TypeInfoFunction const* type, int32_t variadic_after = -1) {

		if (ArchType::aarch64 == generator.options->architecture) {
			return foreign_shim_assembly_aarch64(shim, symbol, offsets,
				foreign_stack_arguments_aarch64(type, variadic_after, OSType::MacOSX == generator.options->os),
				control_flow_integrity(*generator.options));
		}
		if (ArchType::riscv64 == generator.options->architecture) {
			return foreign_shim_assembly_riscv64(shim, symbol, offsets, foreign_stack_arguments_riscv64(type, variadic_after),
				control_flow_integrity(*generator.options));
		}
		// C's convention on Windows and UEFI is Microsoft's x64 one, with shadow space; elsewhere System V's
		const bool windows = OSType::Win32 == generator.options->os || OSType::UEFI == generator.options->os;
		return foreign_shim_assembly(shim, symbol, offsets, foreign_stack_arguments(type, windows), windows,
			control_flow_integrity(*generator.options));
	}

	/*
	 * The assembly of a shim whose stack arguments are copied as a whole, stack_slots of 8 bytes, from above its frame to
	 * its callee's: for symbol, or for function values when it's empty.
	 */
	static std::string foreign_slots_shim(Generator& generator, const std::string& shim, const std::string& symbol,
		const ForeignOffsets& offsets, size_t stack_slots) {

		const bool aarch64 = ArchType::aarch64 == generator.options->architecture;
		const bool riscv = ArchType::riscv64 == generator.options->architecture;
		const bool windows = OSType::Win32 == generator.options->os || OSType::UEFI == generator.options->os;
		const int64_t shadow = windows && !aarch64 ? 32 : 0;
		std::vector<std::pair<int64_t, int64_t>> stack_arguments;
		for (size_t i = 0; i < stack_slots; ++i) {
			const int64_t slot = static_cast<int64_t>(i) * 8;
			// RISC-V's frame pointer is the stack pointer at the shim's entry
			stack_arguments.emplace_back(riscv ? slot : aarch64 ? 32 + slot : 16 + shadow + slot, shadow + slot);
		}
		const bool cfi = control_flow_integrity(*generator.options);
		return aarch64 ? foreign_shim_assembly_aarch64(shim, symbol, offsets, stack_arguments, cfi)
			: riscv ? foreign_shim_assembly_riscv64(shim, symbol, offsets, stack_arguments, cfi)
			: foreign_shim_assembly(shim, symbol, offsets, stack_arguments, windows, cfi);
	}

	/*
	 * The shim a call through a function value of C's convention goes through (docs/calling_convention.md, Calls to
	 * Foreign Code), as a call to a #foreign function does: the same, but calling the function the call left in the
	 * carrier block's foreign_target. Its stack arguments are copied by their count alone, so there's one shim for each
	 * count, which every signature with that many shares. Its address, or null when it can't be made. by_value says how a
	 * type with structs by value passes them, null for one without.
	 */
	static mlir::Value indirect_foreign_shim(Generator& generator, TypeInfoFunction const* type, const ForeignSignature* by_value,
		const ast::Node* where) {

		if (by_value == nullptr && !foreign_fits(generator, type)) {
			unsupported(generator, where, "a call through a C function value can only pass values that fit a register, on x86-64, "
				"AArch64 and RISC-V, so far");
			return mlir::Value();
		}
		ForeignOffsets offsets;
		if (!foreign_offsets(generator, offsets)) {
			unsupported(generator, where, "base/runtime's carrier block isn't what the compiler expects");
			return mlir::Value();
		}
		const size_t stack = by_value != nullptr ? by_value->stack_slots
			: ArchType::aarch64 == generator.options->architecture ? foreign_stack_arguments_aarch64(type, -1, false).size()
			: ArchType::riscv64 == generator.options->architecture ? foreign_stack_arguments_riscv64(type, -1).size()
			: foreign_stack_arguments(type, OSType::Win32 == generator.options->os || OSType::UEFI == generator.options->os).size();
		const std::string shim = std::format("hemera.foreign_indirect.{}", stack);
		if (!generator.module.lookupSymbol<LLVM::LLVMFuncOp>(shim)) {
			generator.module_assembly.push_back(by_value != nullptr ? foreign_slots_shim(generator, shim, std::string(), offsets, stack)
				: foreign_shim_for(generator, shim, std::string(), offsets, type));
		}
		// Declared without a type of its own, since each call gives it the one it's called with
		LLVM::LLVMFuncOp function = assembly_function(generator, shim, no_arguments(generator));
		return LLVM::AddressOfOp::create(generator.builder, generator.loc, function);
	}

	/*
	 * A #foreign function that takes or gives a struct by value: its shim, of the lowered type, copying stack_slots
	 * 8-byte slots of stack arguments, and the function Hemera code calls, which lowers and raises the structs. Both
	 * the declaration's own, since another declaration of the same function may lower differently.
	 */
	static LLVM::LLVMFuncOp foreign_by_value_for(Generator& generator, Declaration* declaration, TypeInfoFunction const* type,
		const ForeignSignature& signature) {

		const std::string shim = std::format("hemera.foreign_by_value.{}", symbol_for(generator, declaration));
		if (!generator.module.lookupSymbol<LLVM::LLVMFuncOp>(shim)) {
			ForeignOffsets offsets;
			if (!foreign_offsets(generator, offsets)) {
				unsupported(generator, declaration->node, "base/runtime's carrier block isn't what the compiler expects");
			}
			else {
				generator.module_assembly.push_back(foreign_slots_shim(generator, shim, text_of(declaration->link_name), offsets,
					signature.stack_slots));
			}
		}
		LLVM::LLVMFuncOp lowered = assembly_function(generator, shim, lowered_foreign_type(generator, type, signature));
		lowered.setCConv(LLVM::cconv::CConv::C);
		mark_lowered_parameters(generator, lowered, type, signature);
		generator.foreign_by_value_shims[declaration] = lowered;
		LLVM::LLVMFuncOp function = foreign_by_value_call(generator, shim + ".call", type, signature, lowered);
		generator.functions[declaration] = function;
		return function;
	}

	/*
	 * A #foreign function: its shim, which is what Hemera code calls, made once, and its library,
	 * for the linker. On x86-64, AArch64 and RISC-V, with parameters and a result that each fit a register, or structs by
	 * value too, through foreign_by_value_for.
	 */
	static LLVM::LLVMFuncOp foreign_function_for(Generator& generator, Declaration* declaration, TypeInfoFunction const* type) {
		const std::string symbol = text_of(declaration->link_name);
		/*
		 * A variadic one's shim is the declaration's own, since another declaration of the same function may pass other
		 * variadic arguments, and its LLVM type is a varargs function's, so calls pass them as C does
		 */
		const int32_t variadic_after = declaration->variadic_after;
		const std::string shim = variadic_after >= 0 ? std::format("hemera.foreign_variadic.{}", symbol_for(generator, declaration))
			: std::format("hemera.foreign.{}", symbol);
		LLVM::LLVMFunctionType llvm_type = function_type(generator, type, false);
		if (variadic_after >= 0) {
			llvm::ArrayRef<mlir::Type> parameters = llvm_type.getParams();
			llvm_type = LLVM::LLVMFunctionType::get(llvm_type.getReturnType(), parameters.take_front(static_cast<size_t>(variadic_after)), true);
		}
		/*
		 * base's C library functions on Linux, like pthread_create, are only called when the program
		 * links C (intrinsics.uses_c_library); otherwise the shim is never run, and stops if it is. So
		 * are base's in compile-time code when the program is for another system than the host's, like
		 * libSystem's for a macOS program compiled on Windows: base's code for that system can't run on
		 * the host's, and the host may not have the function to link
		 */
		const bool other_system = generator.compile_time && generator.target_os != generator.options->os;
		if (((OSType::Linux == generator.options->os && !generator.c_library) || other_system)
			&& is_base_package(declaration->package_path)) {
			if (!generator.module.lookupSymbol<LLVM::LLVMFuncOp>(shim)) {
				const ArchType architecture = generator.options->architecture;
				const char* stop = ArchType::aarch64 == architecture ? "brk #1" : ArchType::riscv64 == architecture ? "ebreak" : "ud2";
				generator.module_assembly.push_back(std::format("\t.text\n\t.p2align 4\n{}:\n\t{}\n", assembly_name(shim), stop));
			}
			LLVM::LLVMFuncOp unused = assembly_function(generator, shim, llvm_type);
			unused.setCConv(LLVM::cconv::CConv::C);
			generator.functions[declaration] = unused;
			return unused;
		}
		generator.libraries.insert(text_of(declaration->foreign_library));
		ast::Node* where = declaration->node;
		const bool fits = foreign_fits(generator, type);
		if (!fits) {
			// A struct by value: lowered as C's convention lowers it, then through a shim of its own
			ForeignSignature signature;
			std::string why = variadic_after >= 0 ? "a variadic #foreign function can only take and give values that fit a register"
				: foreign_signature(generator, type, signature);
			if (why.empty()) {
				return foreign_by_value_for(generator, declaration, type, signature);
			}
			// At the declaration, in its own file, which needn't be the one being generated, or any (--generate-all)
			unsupported_in(generator, file_path_of(declaration->package_path, declaration->file_name), where, why);
		}
		ForeignOffsets offsets;
		if (!generator.module.lookupSymbol<LLVM::LLVMFuncOp>(shim)) {
			if (!foreign_offsets(generator, offsets)) {
				unsupported(generator, where, "base/runtime's carrier block isn't what the compiler expects");
			}
			else if (fits) {
				generator.module_assembly.push_back(foreign_shim_for(generator, shim, symbol, offsets, type, variadic_after));
			}
		}
		LLVM::LLVMFuncOp function = assembly_function(generator, shim, llvm_type);
		function.setCConv(LLVM::cconv::CConv::C);
		generator.functions[declaration] = function;
		return function;
	}

	static void emit_callback_shim(Generator& generator, Declaration* declaration, LLVM::LLVMFuncOp shim, LLVM::LLVMFuncOp body,
		TypeInfoFunction const* type,
		const ForeignSignature* by_value);

	static mlir::Value zero_of(Generator& generator, mlir::Type type);

	/*
	 * Each thread's carrier block, for callbacks from foreign code on Linux with the C library and on
	 * macOS, in thread-local storage, which the C library sets up for every thread
	 * (intrinsics.set_thread_carrier).
	 */
	static LLVM::GlobalOp thread_carrier_global(Generator& generator) {
		constexpr const char* THREAD_CARRIER_SYMBOL = "hemera.thread_carrier";
		LLVM::GlobalOp carrier = generator.module.lookupSymbol<LLVM::GlobalOp>(THREAD_CARRIER_SYMBOL);
		if (!carrier) {
			mlir::OpBuilder::InsertionGuard guard(generator.builder);
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			mlir::Type pointer = LLVM::LLVMPointerType::get(generator.context);
			/*
			 * An executable's own thread-local storage is at a fixed offset from the thread pointer; only a shared
			 * library's needs __tls_get_addr, which RISC-V's linker, unlike x86-64's and AArch64's, doesn't relax away
			 */
			const LLVM::ThreadLocalMode mode = generator.options->typed_library ? LLVM::ThreadLocalMode::GeneralDynamic
				: LLVM::ThreadLocalMode::LocalExec;
			carrier = LLVM::GlobalOp::create(generator.builder, generator.loc, pointer, false, LLVM::Linkage::Internal,
				THREAD_CARRIER_SYMBOL, mlir::Attribute(), 8, 0, true, mode);
			generator.builder.setInsertionPointToStart(generator.builder.createBlock(&carrier.getInitializerRegion()));
			LLVM::ReturnOp::create(generator.builder, generator.loc, zero_of(generator, pointer));
		}
		return carrier;
	}

	// intrinsics.process_state's global: base/runtime's ProcessState, zeroed, made the first time. Null without one.
	static LLVM::GlobalOp process_state_global(Generator& generator) {
		constexpr const char* PROCESS_STATE_SYMBOL = "hemera.process_state";
		LLVM::GlobalOp state = generator.module.lookupSymbol<LLVM::GlobalOp>(PROCESS_STATE_SYMBOL);
		Declaration* state_declaration = base_declaration_named(generator, "runtime", "ProcessState");
		if (!state && state_declaration != nullptr && state_declaration->type_value != nullptr) {
			TypeInfo* state_type = state_declaration->type_value;
			mlir::OpBuilder::InsertionGuard guard(generator.builder);
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			mlir::Type type = llvm_type(generator, state_type);
			state = LLVM::GlobalOp::create(generator.builder, generator.loc, type, false, LLVM::Linkage::Internal, PROCESS_STATE_SYMBOL,
				mlir::Attribute(), std::max<size_t>(state_type->alignment, 1));
			generator.builder.setInsertionPointToStart(generator.builder.createBlock(&state.getInitializerRegion()));
			LLVM::ReturnOp::create(generator.builder, generator.loc, zero_of(generator, type));
		}
		return state;
	}

	/*
	 * A typed library's pointer to its process state (docs/compilation.md, Typed Libraries): its own at first, the
	 * program's once runtime.bind_libraries binds it, through the interface record's process_state.
	 */
	static LLVM::GlobalOp process_state_pointer_global(Generator& generator, LLVM::GlobalOp state) {
		constexpr const char* POINTER_SYMBOL = "hemera.process_state_pointer";
		LLVM::GlobalOp shared = generator.module.lookupSymbol<LLVM::GlobalOp>(POINTER_SYMBOL);
		if (!shared) {
			mlir::OpBuilder::InsertionGuard guard(generator.builder);
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			shared = LLVM::GlobalOp::create(generator.builder, generator.loc, pointer_type(generator), false, LLVM::Linkage::Internal,
				POINTER_SYMBOL, mlir::Attribute(), 8);
			generator.builder.setInsertionPointToStart(generator.builder.createBlock(&shared.getInitializerRegion()));
			LLVM::ReturnOp::create(generator.builder, generator.loc, LLVM::AddressOfOp::create(generator.builder, generator.loc, state).getResult());
		}
		return shared;
	}

	/*
	 * The function a declaration is, declared now and generated later. Exported functions and the
	 * freestanding entry keep their own names, for the linker and other languages.
	 */
	/*
	 * The library a declaration's calls go through (docs/compilation.md, Typed Libraries): one the program links, if
	 * it's an #export function of that library's package. Generic functions are instantiated in the program as ever.
	 */
	static const LinkedLibrary* linked_library_of(Generator& generator, Declaration* declaration) {
		if (generator.options == nullptr || generator.options->libraries.empty() || generator.compile_time
			|| DeclarationKind::FUNCTION != declaration->kind || declaration->generic != nullptr || declaration->package_path == nullptr
			|| declaration->node == nullptr || declaration->foreign_library != nullptr || !has_name_directive(declaration, "#export")) {
			return nullptr;
		}
		const std::filesystem::path package = std::filesystem::path(std::string_view(*declaration->package_path)).lexically_normal();
		for (const LinkedLibrary& library : generator.options->libraries) {
			if (package == library.root.lexically_normal()) {
				return &library;
			}
		}
		return nullptr;
	}

	/*
	 * A call to a library's export: a function of the export's own type that calls through its slot, which the
	 * runtime fills before main (runtime.bind_libraries), inlined into each call, so a call is one load and an
	 * indirect call. Nothing of the export's own is generated here.
	 */
	static LLVM::LLVMFuncOp import_for(Generator& generator, Declaration* declaration, const LinkedLibrary& library) {
		auto type = static_cast<TypeInfoFunction const*>(declaration->value_type);
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		mlir::OpBuilder::InsertionGuard guard(b);
		b.setInsertionPointToEnd(generator.module.getBody());
		const std::string name = symbol_for(generator, declaration);
		auto slot = LLVM::GlobalOp::create(b, l, pointer_type(generator), false, LLVM::Linkage::Internal, name + ".slot",
			mlir::Attribute(), 8);
		{
			mlir::OpBuilder::InsertionGuard initializing(b);
			b.setInsertionPointToStart(b.createBlock(&slot.getInitializerRegion()));
			LLVM::ReturnOp::create(b, l, zero_of(generator, pointer_type(generator)));
		}
		LLVM::LLVMFunctionType signature = function_type(generator, type, takes_context(generator, type, declaration));
		auto stub = LLVM::LLVMFuncOp::create(b, l, name, signature, LLVM::Linkage::Internal);
		stub.setCConv(convention_of(generator, type));
		stub.setPassthroughAttr(b.getArrayAttr({ b.getStringAttr("alwaysinline") }));
		generator.functions[declaration] = stub;
		mlir::Block* body = stub.addEntryBlock(b);
		b.setInsertionPointToEnd(body);
		std::vector<mlir::Value> operands{ LLVM::LoadOp::create(b, l, pointer_type(generator), LLVM::AddressOfOp::create(b, l, slot)) };
		for (mlir::BlockArgument argument : body->getArguments()) {
			operands.push_back(argument);
		}
		auto call = LLVM::CallOp::create(b, l, signature, operands);
		call.setCConv(convention_of(generator, type));
		if (llvm::isa<LLVM::LLVMVoidType>(signature.getReturnType())) {
			LLVM::ReturnOp::create(b, l, mlir::ValueRange{});
		}
		else {
			LLVM::ReturnOp::create(b, l, call.getResult());
		}
		generator.linked_imports.push_back({ declaration, slot, library.file });
		return stub;
	}

	static LLVM::LLVMFuncOp function_for(Generator& generator, Declaration* declaration) {
		auto iter = generator.functions.find(declaration);
		if (iter != generator.functions.end()) {
			return iter->second;
		}
		auto type = static_cast<TypeInfoFunction const*>(declaration->value_type);
		if (const LinkedLibrary* library = linked_library_of(generator, declaration)) {
			return import_for(generator, declaration, *library);
		}
		if (is_entry_function(type)) {
			return entry_function_for(generator, declaration, type);
		}
		if (declaration->foreign_library != nullptr) {
			return foreign_function_for(generator, declaration, type);
		}
		const bool exported = has_name_directive(declaration, "#export") || is_freestanding_entry(generator, declaration);
		mlir::OpBuilder::InsertionGuard guard(generator.builder);
		generator.builder.setInsertionPointToEnd(generator.module.getBody());
		std::string name = exported ? export_symbol(declaration) : symbol_for(generator, declaration);
		if (exported) {
			generator.symbols.insert(name);
		}
		const bool callback = is_callback(generator, type);
		/*
		 * A .c function that takes or gives a struct by value: what C calls, which has its name, takes them as C's
		 * convention passes them (docs/directives.md, #foreign), and calls the body with them put back together
		 */
		ForeignSignature signature;
		bool by_value = text_of(type->calling_convention) == "c" && has_struct_by_value(type);
		if (by_value) {
			const std::string why = foreign_signature(generator, type, signature);
			if (!why.empty()) {
				unsupported_in(generator, file_path_of(declaration->package_path, declaration->file_name), declaration->node, why);
				by_value = false;
			}
		}
		/*
		 * Compile-time code: a function an earlier run compiled is called there, only declared here; any other
		 * is defined for later runs to call too
		 */
		const bool shared = generator.links.library != nullptr && !exported && !callback && !by_value;
		if (shared) {
			name = compile_time_symbol(*generator.links.library, declaration, name);
		}
		if (shared && compile_time_library_has(*generator.links.library, name)) {
			LLVM::LLVMFuncOp compiled = LLVM::LLVMFuncOp::create(generator.builder, generator.loc, name,
				function_type(generator, type, takes_context(generator, type, declaration)), LLVM::Linkage::External);
			compiled.setCConv(convention_of(generator, type));
			generator.links.uses.push_back(name);
			generator.functions[declaration] = compiled;
			return compiled;
		}
		if (shared) {
			generator.links.defines.push_back(name);
		}
		LLVM::LLVMFuncOp function = LLVM::LLVMFuncOp::create(generator.builder, generator.loc, name,
			by_value ? lowered_foreign_type(generator, type, signature)
				: function_type(generator, type, takes_context(generator, type, declaration) && !callback),
			exported || shared ? LLVM::Linkage::External : LLVM::Linkage::Internal);
		LLVM::LLVMFuncOp shim;
		if (callback || by_value) {
			// The function is its body, generated like any other; the shim, called by foreign code, has its name
			shim = function;
			function = LLVM::LLVMFuncOp::create(generator.builder, generator.loc, name + ".body",
				function_type(generator, type, callback), LLVM::Linkage::Internal);
			if (callback) {
				function.setCConv(system_v_on_windows(*generator.options) ? LLVM::cconv::CConv::X86_64_SysV : LLVM::cconv::CConv::C);
			}
			if (by_value) {
				mark_lowered_parameters(generator, shim, type, signature);
			}
		}
		std::vector<mlir::Attribute> attributes;
		if (type->never_returns) {
			attributes.push_back(generator.builder.getStringAttr("noreturn"));
		}
		/*
		 * #threaded_dispatch is for one big loop, which stays a function of its own: inlined, its loop would be in a
		 * function without the attribute
		 */
		const bool threaded = has_name_directive(declaration, "#threaded_dispatch");
		if (threaded) {
			attributes.push_back(generator.builder.getStringAttr(THREADED_DISPATCH_ATTRIBUTE));
		}
		if (threaded || has_name_directive(declaration, "#no_inline")) {
			attributes.push_back(generator.builder.getStringAttr("noinline"));
		}
		const bool grows = TargetStackCheck::Morestack == generator.options->stack_check && morestack_ready(generator, declaration);
		if ((TargetStackCheck::Trap == generator.options->stack_check || grows) && takes_context(generator, type, declaration)) {
			/*
			 * The prologue compares the stack pointer with the carrier block's stack_limit, at [r14] or
			 * [x28], and traps or grows without room (apps/compiler/third-party/patches/llvm). Functions
			 * without a context don't have a carrier yet.
			 */
			auto pair = [&](std::string_view key, std::string_view text) {
				return generator.builder.getArrayAttr({ generator.builder.getStringAttr(key), generator.builder.getStringAttr(text) });
			};
			attributes.push_back(generator.builder.getStringAttr("split-stack"));
			attributes.push_back(pair("split-stack-limit-register", carrier_register_name(*generator.options)));
			attributes.push_back(pair("split-stack-limit-offset", "0"));
			if (grows) {
				attributes.push_back(pair("split-stack-morestack", MORESTACK_SYMBOL));
			}
			else {
				attributes.push_back(pair("split-stack-failure", "trap"));
			}
		}
		if (!attributes.empty()) {
			function.setPassthroughAttr(generator.builder.getArrayAttr(attributes));
		}
		// LLVM takes a function's features instead of the target's, so they're the target's and its own
		if (declaration->target_features != nullptr) {
			const std::string base_features = target_features(*generator.options);
			function.setTargetFeaturesAttr(LLVM::TargetFeaturesAttr::get(generator.context,
				base_features.empty() ? text_of(declaration->target_features)
				: std::format("{},{}", base_features, text_of(declaration->target_features))));
		}
		if (!callback) {
			function.setCConv(convention_of(generator, type));
		}
		if (has_convention(type, "interrupt")) {
			if (!type->input.empty() && is_variant(type->input[0].type, TypeInfoVariant::POINTER)) {
				TypeInfo* frame = static_cast<TypeInfoPointer const*>(base(type->input[0].type))->base_type;
				function.setArgAttr(0, LLVM::LLVMDialect::getByValAttrName(), mlir::TypeAttr::get(llvm_type(generator, frame)));
			}
		}
		if (callback || by_value) {
			shim.setCConv(LLVM::cconv::CConv::C);
			generator.functions[declaration] = shim;
			generator.entry_bodies[declaration] = function;
			generator.pending.push_back(declaration);
			if (callback) {
				emit_callback_shim(generator, declaration, shim, function, type, by_value ? &signature : nullptr);
			}
			else {
				emit_by_value_entry(generator, shim, function, type, signature);
			}
			return shim;
		}
		generator.functions[declaration] = function;
		generator.pending.push_back(declaration);
		return function;
	}
	/*
	 * A function as a value: its address, what a call through it, or foreign code given it, calls. A #foreign function
	 * with a struct by value's is its shim, called as C calls it, not what Hemera code calls by name.
	 */
	static mlir::Value function_value(Generator& generator, Declaration* declaration) {
		LLVM::LLVMFuncOp function = function_for(generator, declaration);
		auto shim = generator.foreign_by_value_shims.find(declaration);
		return LLVM::AddressOfOp::create(generator.builder, generator.loc,
			shim != generator.foreign_by_value_shims.end() ? shim->second : function);
	}


	// A string's bytes as a global, the same one for the same text.
	static mlir::Value string_bytes(Generator& generator, const std::string& text) {
		auto iter = generator.strings.find(text);
		LLVM::GlobalOp global;
		if (iter != generator.strings.end()) {
			global = iter->second;
		}
		else {
			mlir::OpBuilder::InsertionGuard guard(generator.builder);
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			// With a null after it, so it works as a cstring too
			std::string with_null = text;
			with_null.push_back('\0');
			global = LLVM::GlobalOp::create(generator.builder, generator.loc, bytes_type(generator, with_null.size()), true,
				LLVM::Linkage::Private, std::format("string.{}", generator.strings.size()),
				generator.builder.getStringAttr(with_null), 1);
			generator.strings[text] = global;
		}
		return LLVM::AddressOfOp::create(generator.builder, generator.loc, global);
	}

	// A literal's text without its quotes, with escapes like \n replaced.
	static std::string literal_text(InternedString literal) {
		std::string text = text_of(literal);
		if (text.size() >= 2 && (text.front() == '"' || text.front() == '\'')) {
			text = text.substr(1, text.size() - 2);
		}
		std::string result;
		for (size_t i = 0; i < text.size(); ++i) {
			if (text[i] != '\\' || i + 1 >= text.size()) {
				result += text[i];
				continue;
			}
			const char escaped = text[++i];
			result += escaped == 'n' ? '\n' : escaped == 't' ? '\t' : escaped == 'r' ? '\r' : escaped == '0' ? '\0' : escaped;
		}
		return result;
	}

	static mlir::Value string_value(Generator& generator, const std::string& text, TypeInfo const* type) {
		mlir::Value data = string_bytes(generator, text);
		if (is_raw_string(type)) {
			return data;
		}
		return make_view(generator, constant_int(generator, usize_type(generator), static_cast<int64_t>(text.size())), data);
	}

	static uint64_t parse_integer(std::string text) {
		std::erase(text, '_');
		int radix = 10;
		if (text.starts_with("0x")) {
			radix = 16;
		}
		else if (text.starts_with("0o")) {
			radix = 8;
		}
		else if (text.starts_with("0b")) {
			radix = 2;
		}
		return std::stoull(radix == 10 ? text : text.substr(2), nullptr, radix);
	}

	static size_t variant_named(TypeInfo const* type, std::string_view name) {
		auto union_type = static_cast<TypeInfoUnion const*>(base(type));
		for (size_t i = 0; i < union_type->variants.size(); ++i) {
			if (std::string_view(*union_type->variants[i].name) == name) {
				return i;
			}
		}
		return union_type->variants.size();
	}

	// ---------------------------------------------------------------------------------------------
	// Conversions

	static mlir::Value convert(Generator& generator, mlir::Value v, TypeInfo const* from, TypeInfo const* to);

	// A union value of a variant, with its values.
	static mlir::Value make_variant(Generator& generator, TypeInfo* type, size_t variant, const std::vector<mlir::Value>& values,
		const std::vector<TypeInfo*>& value_types) {

		auto union_type = static_cast<TypeInfoUnion const*>(base(type));
		if (union_type->null_is_none) {
			// Some is the pointer itself, None is null
			const size_t some = union_type->value_index();
			if (variant != some || values.empty()) {
				return zero_of(generator, pointer_type(generator));
			}
			return convert(generator, values[0], value_types[0], union_type->variants[some].types[0]);
		}
		if (values.empty()) {
			// Only the tag, which works in a constant too
			return union_of_tag(generator, type, static_cast<int64_t>(variant));
		}
		mlir::Value tag = constant_int(generator, llvm_type(generator, union_type->tag_type), static_cast<int64_t>(variant));
		if (!in_function(generator)) {
			/*
			 * A constant has no memory to build it in: a packed struct laid out like this variant
			 * instead, the tag, the values at their offsets, and zeros between, which a global takes
			 * as its type (global_for), and which reads the same through the union's
			 */
			const UnionVariant& chosen = union_type->variants[variant];
			std::vector<mlir::Type> fields{ tag.getType() };
			std::vector<mlir::Value> parts{ tag };
			size_t at = union_type->tag_type->size;
			mlir::Type byte = integer_type(generator, 1);
			auto pad_to = [&](size_t offset) {
				if (offset > at) {
					mlir::Type padding = LLVM::LLVMArrayType::get(byte, offset - at);
					fields.push_back(padding);
					parts.push_back(zero_of(generator, padding));
					at = offset;
				}
			};
			for (size_t i = 0; i < values.size() && i < chosen.offsets.size(); ++i) {
				pad_to(chosen.offsets[i]);
				mlir::Value part = convert(generator, values[i], value_types[i], chosen.types[i]);
				fields.push_back(part.getType());
				parts.push_back(part);
				at = chosen.offsets[i] + chosen.types[i]->size;
			}
			pad_to(type->size);
			mlir::Type shaped = LLVM::LLVMStructType::getLiteral(generator.context, fields, true);
			mlir::Value result = zero_of(generator, shaped);
			for (size_t i = 0; i < parts.size(); ++i) {
				result = insert(generator, result, parts[i], { static_cast<int64_t>(i) });
			}
			return result;
		}
		mlir::Value slot = make_slot(generator, type);
		store_zero(generator, type, slot);
		store(generator, tag, slot);
		const UnionVariant& chosen = union_type->variants[variant];
		for (size_t i = 0; i < values.size() && i < chosen.offsets.size(); ++i) {
			store(generator, convert(generator, values[i], value_types[i], chosen.types[i]),
				offset_address(generator, slot, chosen.offsets[i]));
		}
		return load(generator, type, slot);
	}

	// A literal as a constant of type.
	static mlir::Value emit_literal(Generator& generator, ast::Node* node, TypeInfo* type) {
		const TokenType token = node->value.type;
		mlir::Type target = llvm_type(generator, type);
		/*
		 * A number as a complex number or a quaternion: an imaginary one, like 2i, 2j or 2k, its part, and a real one its
		 * real part, the rest 0
		 */
		if (is_composite(type) && (TokenType::LITERAL_INTEGER == token || TokenType::LITERAL_FLOATING_POINT == token
			|| TokenType::LITERAL_IMAGINARY == token)) {
			auto composite = static_cast<TypeInfoComposite const*>(base(type));
			std::string text = text_of(node->value.value);
			std::erase(text, '_');
			int part = composite_part(type, "real");
			if (TokenType::LITERAL_IMAGINARY == token && !text.empty()) {
				part = composite_part(type, text.back() == 'i' ? "imag" : text.back() == 'j' ? "jmag" : "kmag");
				text.pop_back();
			}
			mlir::Type part_type = llvm_type(generator, composite->part_type);
			llvm::APFloat number(std::stod(text));
			bool lost = false;
			number.convert(llvm::cast<mlir::FloatType>(part_type).getFloatSemantics(), llvm::APFloat::rmNearestTiesToEven, &lost);
			return insert(generator, zero_of(generator, target), LLVM::ConstantOp::create(generator.builder, generator.loc, part_type, number),
				{ static_cast<int64_t>(part) });
		}
		if (TokenType::LITERAL_STRING == token) {
			return string_value(generator, ast::string_value(node), type);
		}
		if (TokenType::LITERAL_CHAR == token) {
			return constant_int(generator, target, ast::character_value(node));
		}
		if (TokenType::KEYWORD_TRUE == token || TokenType::KEYWORD_FALSE == token) {
			return constant_int(generator, target, TokenType::KEYWORD_TRUE == token ? 1 : 0);
		}
		if (TokenType::KEYWORD_NULL == token) {
			if (is_variant(type, TypeInfoVariant::UNION)) {
				// An optional's None
				return make_variant(generator, type, variant_named(type, "None"), {}, {});
			}
			return zero_of(generator, target);
		}
		if (TokenType::LITERAL_FLOATING_POINT == token || is_float(type)) {
			std::string text = text_of(node->value.value);
			std::erase(text, '_');
			llvm::APFloat number(std::stod(text));
			bool lost = false;
			number.convert(llvm::cast<mlir::FloatType>(target).getFloatSemantics(), llvm::APFloat::rmNearestTiesToEven, &lost);
			return LLVM::ConstantOp::create(generator.builder, generator.loc, target, number);
		}
		return constant_int(generator, target, static_cast<int64_t>(parse_integer(text_of(node->value.value))));
	}

	// An untyped integer whose value the checker worked out, as a constant of type.
	static mlir::Value known_integer(Generator& generator, const CheckedNode& known, TypeInfo* type) {
		mlir::Type target = llvm_type(generator, type);
		if (is_float(type)) {
			llvm::APFloat number(static_cast<double>(known.integer_magnitude) * (known.integer_negative ? -1.0 : 1.0));
			bool lost = false;
			number.convert(llvm::cast<mlir::FloatType>(target).getFloatSemantics(), llvm::APFloat::rmNearestTiesToEven, &lost);
			return LLVM::ConstantOp::create(generator.builder, generator.loc, target, number);
		}
		const unsigned bits = llvm::cast<mlir::IntegerType>(target).getWidth();
		llvm::APInt number(std::max(bits, 64u), known.integer_magnitude);
		if (known.integer_negative) {
			number.negate();
		}
		return LLVM::ConstantOp::create(generator.builder, generator.loc, target,
			generator.builder.getIntegerAttr(target, number.trunc(bits)));
	}

	// A union's tag, from where it is.
	static mlir::Value union_tag(Generator& generator, mlir::Value address, TypeInfo const* type) {
		auto union_type = static_cast<TypeInfoUnion const*>(base(type));
		if (union_type->null_is_none) {
			// Some's tag unless the pointer is null, then None's: whichever of 0 and 1 says it's there
			mlir::Value pointer = LLVM::LoadOp::create(generator.builder, generator.loc, pointer_type(generator), address);
			const bool some_is_one = union_type->value_index() == 1;
			mlir::Value present = LLVM::ICmpOp::create(generator.builder, generator.loc,
				some_is_one ? LLVM::ICmpPredicate::ne : LLVM::ICmpPredicate::eq, pointer, zero_of(generator, pointer_type(generator)));
			return LLVM::ZExtOp::create(generator.builder, generator.loc, llvm_type(generator, union_type->tag_type), present);
		}
		return load(generator, union_type->tag_type, address);
	}

	// Whether a type is a 128-bit integer, or a vector of them.
	static bool is_wide_integer(mlir::Type type) {
		if (auto vector = llvm::dyn_cast<mlir::VectorType>(type)) {
			type = vector.getElementType();
		}
		return type.isInteger(128);
	}

	/*
	 * One of base/runtime/wide.hsc's functions, called on values, or on each lane of vectors: what no processor has an
	 * instruction for on 128-bit integers, which LLVM would call the C library's __udivti3 and the rest for.
	 */
	static mlir::Value wide_call(Generator& generator, std::string_view name, mlir::Type target,
		std::initializer_list<mlir::Value> arguments) {

		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		Declaration* declaration = base_declaration_named(generator, "runtime", name);
		if (declaration == nullptr) {
			unsupported(generator, nullptr, "128-bit integers can't be divided or converted without base:runtime");
			return LLVM::PoisonOp::create(b, l, target);
		}
		LLVM::LLVMFuncOp called = function_for(generator, declaration);
		auto call_on = [&](const std::vector<mlir::Value>& values) {
			auto call = LLVM::CallOp::create(b, l, called, values);
			call.setCConv(called.getCConv());
			return call.getResult();
		};
		auto vector = llvm::dyn_cast<mlir::VectorType>(target);
		if (!vector) {
			return call_on(arguments);
		}
		mlir::Value made = LLVM::PoisonOp::create(b, l, target);
		for (int64_t i = 0; i < vector.getNumElements(); ++i) {
			mlir::Value index = LLVM::ConstantOp::create(b, l, b.getI32Type(), static_cast<int32_t>(i));
			std::vector<mlir::Value> lanes;
			for (mlir::Value argument : arguments) {
				lanes.push_back(LLVM::ExtractElementOp::create(b, l, argument, index));
			}
			made = LLVM::InsertElementOp::create(b, l, made, call_on(lanes), index);
		}
		return made;
	}

	// An integer, or a vector of them, as a float: the nearest, ties to even.
	static mlir::Value integer_to_float(Generator& generator, mlir::Type target, mlir::Value v, bool is_signed) {
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		if (is_wide_integer(v.getType()) && in_function(generator)) {
			auto vector = llvm::dyn_cast<mlir::VectorType>(target);
			const unsigned width = (vector ? vector.getElementType() : target).getIntOrFloatBitWidth();
			return wide_call(generator, width == 64 ? (is_signed ? "f64_of_i128" : "f64_of_u128")
				: width == 32 ? (is_signed ? "f32_of_i128" : "f32_of_u128") : (is_signed ? "f16_of_i128" : "f16_of_u128"),
				target, { v });
		}
		return is_signed ? static_cast<mlir::Value>(LLVM::SIToFPOp::create(b, l, target, v))
			: static_cast<mlir::Value>(LLVM::UIToFPOp::create(b, l, target, v));
	}

	/*
	 * A float, or a vector of them, cast to an integer type (docs/operators.md, Casting operators): saturating, as
	 * LLVM's fptosi.sat and fptoui.sat, so past the type's range it's the type's least or most, and a NaN is 0, never
	 * LLVM's poison. intrinsics.to_integer_unchecked is the plain conversion, for code that's proved its range.
	 */
	static mlir::Value saturated_to_integer(Generator& generator, mlir::Type target, mlir::Value v, bool is_signed) {
		if (is_wide_integer(target) && in_function(generator)) {
			mlir::Type wide = generator.builder.getF64Type();
			if (auto vector = llvm::dyn_cast<mlir::VectorType>(target)) {
				wide = mlir::VectorType::get(vector.getShape(), wide);
			}
			// Every narrower float is an f64 exactly
			if (v.getType() != wide) {
				v = LLVM::FPExtOp::create(generator.builder, generator.loc, wide, v);
			}
			return wide_call(generator, is_signed ? "i128_of_f64" : "u128_of_f64", target, { v });
		}
		auto call = LLVM::CallIntrinsicOp::create(generator.builder, generator.loc, target,
			generator.builder.getStringAttr(is_signed ? "llvm.fptosi.sat" : "llvm.fptoui.sat"), mlir::ValueRange{ v });
		return call.getResult(0);
	}

	/*
	 * A constant's value, made again where the builder is, like in another global's initializer: the operations it's
	 * made by, which have no effects, and what they use, each once. False if one has a region or an effect, like
	 * reading memory, or is an argument.
	 */
	static bool copy_constant(Generator& generator, mlir::Value constant, mlir::IRMapping& copied) {
		if (copied.contains(constant)) {
			return true;
		}
		// Not recursive: a large literal is a long chain of inserts
		std::vector<mlir::Operation*> waiting{ constant.getDefiningOp() };
		while (!waiting.empty()) {
			mlir::Operation* made_by = waiting.back();
			if (made_by == nullptr || made_by->getNumRegions() != 0 || !mlir::isMemoryEffectFree(made_by)) {
				return false;
			}
			if (made_by->getNumResults() != 0 && copied.contains(made_by->getResult(0))) {
				waiting.pop_back();
				continue;
			}
			const size_t before = waiting.size();
			for (mlir::Value used : made_by->getOperands()) {
				if (!copied.contains(used)) {
					waiting.push_back(used.getDefiningOp());
				}
			}
			if (waiting.size() == before) {
				generator.builder.clone(*made_by, copied);
				waiting.pop_back();
			}
		}
		return true;
	}

	// What a constant's value being generated is, for a message, with a space after it.
	static std::string constant_being_made(Generator& generator) {
		const StructMember* field = generator.state != nullptr ? generator.state->field_default : nullptr;
		return field != nullptr ? std::format("{}'s default value ", text_of(field->name)) : std::string("a constant's value ");
	}

	/*
	 * The address of a read-only global holding a copy of a constant's value, for what points to it, a view or an
	 * any, to, in another constant's value or a field's default.
	 */
	static mlir::Value constant_copy(Generator& generator, mlir::Value constant, TypeInfo const* type, TypeInfo const* to) {
		const std::string whose = constant_being_made(generator);
		return constant_global(generator, constant.getType(), std::max<size_t>(type->alignment, 1),
			std::format("elements.{}", generator.compile_time_globals++), [&]() {
				mlir::IRMapping copied;
				if (!copy_constant(generator, constant, copied)) {
					unsupported(generator, nullptr, std::format("the {} in {}can't be a {} yet, since it isn't known before the "
						"program runs", to_string(type), whose, to_string(to)));
					return zero_of(generator, constant.getType());
				}
				return copied.lookup(constant);
			});
	}

	// Whether what's generated is a field's default (FunctionState::field_default).
	static bool in_field_default(Generator& generator) {
		return generator.state != nullptr && generator.state->field_default != nullptr;
	}

	// A value converted to a type it implicitly converts to (docs/types.md, Implicit Casting), or cast to.
	static mlir::Value convert(Generator& generator, mlir::Value v, TypeInfo const* from, TypeInfo const* to) {
		if (from == nullptr || to == nullptr || !v) {
			return v;
		}
		TypeInfo const* source = base(from);
		TypeInfo const* destination = base(to);
		if (source == destination) {
			return v;
		}
		// A matrix and the array of its elements are the same bits, column by column (docs/types.md, Matrices)
		if ((TypeInfoVariant::MATRIX == source->variant && TypeInfoVariant::ARRAY == destination->variant)
			|| (TypeInfoVariant::ARRAY == source->variant && TypeInfoVariant::MATRIX == destination->variant)) {
			return v;
		}
		/*
		 * To a complex number or a quaternion: one of another size part by part, or a real number as its real part
		 * (docs/types.md, Complex Numbers and Quaternions)
		 */
		if (is_composite(destination) && source->variant == destination->variant) {
			auto from_parts = static_cast<TypeInfoComposite const*>(source);
			auto to_parts = static_cast<TypeInfoComposite const*>(destination);
			mlir::Value result = zero_of(generator, llvm_type(generator, destination));
			for (size_t i = 0; i < to_parts->parts; ++i) {
				result = insert(generator, result, convert(generator, extract(generator, v, static_cast<int64_t>(i)), from_parts->part_type,
					to_parts->part_type), { static_cast<int64_t>(i) });
			}
			return result;
		}
		if (is_composite(destination) && (TypeInfoVariant::INTEGER == source->variant || TypeInfoVariant::FLOAT == source->variant)) {
			auto to_parts = static_cast<TypeInfoComposite const*>(destination);
			return insert(generator, zero_of(generator, llvm_type(generator, destination)), convert(generator, v, from, to_parts->part_type),
				{ static_cast<int64_t>(composite_part(destination, "real")) });
		}
		/*
		 * docs/types.md, Endian-Specific Types: a value of one is its bytes in its order, as an integer, swapped and
		 * reinterpreted to and from its native type, through which it converts to and from any other number
		 */
		const auto numeric = [](TypeInfo const* type) {
			return TypeInfoVariant::INTEGER == type->variant || TypeInfoVariant::FLOAT == type->variant;
		};
		if (TypeInfo* native = native_of(const_cast<TypeInfo*>(from)); native != from && (numeric(destination)
			|| TypeInfoVariant::ANY == destination->variant)) {
			mlir::Value bits = is_byte_swapped(from) ? static_cast<mlir::Value>(LLVM::ByteSwapOp::create(generator.builder, generator.loc, v)) : v;
			if (is_float(native)) {
				bits = LLVM::BitcastOp::create(generator.builder, generator.loc, llvm_type(generator, native), bits);
			}
			return convert(generator, bits, native, to);
		}
		if (TypeInfo* native = native_of(const_cast<TypeInfo*>(to)); native != to && numeric(source)) {
			mlir::Value bits = convert(generator, v, from, native);
			if (is_float(native)) {
				bits = LLVM::BitcastOp::create(generator.builder, generator.loc, llvm_type(generator, to), bits);
			}
			return is_byte_swapped(to) ? static_cast<mlir::Value>(LLVM::ByteSwapOp::create(generator.builder, generator.loc, bits)) : bits;
		}
		mlir::Type target = llvm_type(generator, to);
		// Into an any: a pointer to a copy of it, and its type
		if (TypeInfoVariant::ANY == destination->variant) {
			mlir::Value slot;
			if (in_field_default(generator)) {
				slot = constant_copy(generator, v, from, to);
			}
			else {
				slot = make_slot(generator, from);
				store(generator, v, slot);
			}
			mlir::Value result = LLVM::UndefOp::create(generator.builder, generator.loc, target);
			result = insert(generator, result, slot, { 0 });
			return insert(generator, result, type_descriptor(generator, from), { 1 });
		}
		// A static array as a view of its elements, or a dynamic array's
		if (TypeInfoVariant::ARRAY == source->variant && TypeInfoVariant::ARRAY == destination->variant
			&& ArrayType::VIEW == static_cast<TypeInfoArray const*>(destination)->array_type) {
			auto array = static_cast<TypeInfoArray const*>(source);
			if (ArrayType::STATIC == array->array_type) {
				/*
				 * In a constant's value or a field's default, the elements are a read-only global of their own; one
				 * changed through its view can't be
				 */
				if (!in_function(generator) || in_field_default(generator)) {
					if (static_cast<TypeInfoArray const*>(destination)->is_mutable) {
						unsupported(generator, nullptr, std::format("{}has a {} of an array, which it could change, but a "
							"constant's can't be", constant_being_made(generator), to_string(to)));
						return zero_of(generator, target);
					}
					mlir::Value elements = constant_copy(generator, v, from, to);
					return make_view(generator, constant_int(generator, usize_type(generator), static_cast<int64_t>(array->count)), elements);
				}
				mlir::Value slot = make_slot(generator, from);
				store(generator, v, slot);
				return make_view(generator, constant_int(generator, usize_type(generator), static_cast<int64_t>(array->count)), slot);
			}
			return make_view(generator, extract(generator, v, 0), extract(generator, v, 1));
		}
		/*
		 * A value as an optional or result holding it: Some or Ok, the first variant. The value may
		 * be a union itself, like a ConsoleError as a ConsoleError?
		 */
		TypeInfo const* held = TypeInfoVariant::UNION == destination->variant ? held_type(destination) : nullptr;
		if (TypeInfoVariant::UNION == destination->variant
			&& (TypeInfoVariant::UNION != source->variant || (held != nullptr && base(held) == source))) {
			return make_variant(generator, const_cast<TypeInfo*>(to), value_variant(to), { v }, { const_cast<TypeInfo*>(from) });
		}
		// Through a using, the struct it includes
		if (TypeInfoVariant::STRUCT == source->variant && TypeInfoVariant::STRUCT == destination->variant) {
			for (const StructMember& member : static_cast<TypeInfoStruct const*>(source)->members) {
				if (member.is_using && base(member.member_type) == destination) {
					if (!in_function(generator)) {
						// In a constant's value: its element, which a #union struct's members don't have
						llvm_type(generator, source);
						const int64_t index = generator.member_elements[static_cast<TypeInfoStruct const*>(source)]
							[static_cast<size_t>(&member - static_cast<TypeInfoStruct const*>(source)->members.data())];
						if (index < 0) {
							unsupported(generator, nullptr, "a constant #union struct as one it includes isn't supported yet");
							return zero_of(generator, target);
						}
						return extract(generator, v, index);
					}
					mlir::Value slot = make_slot(generator, from);
					store(generator, v, slot);
					return load(generator, to, offset_address(generator, slot, member.offset));
				}
			}
			return v;
		}
		mlir::Type from_type = v.getType();
		if (from_type == target) {
			return v;
		}
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		/*
		 * A vector to one of as many lanes, each converted as a number is: the same instructions, on the whole vector
		 * (docs/types.md, Vectors)
		 */
		if (TypeInfoVariant::VECTOR == source->variant && TypeInfoVariant::VECTOR == destination->variant
			&& llvm::isa<mlir::VectorType>(from_type) && llvm::isa<mlir::VectorType>(target)) {
			TypeInfo const* from_lane = static_cast<TypeInfoVector const*>(source)->element_type;
			TypeInfo const* to_lane = static_cast<TypeInfoVector const*>(destination)->element_type;
			mlir::Type from_element = llvm::cast<mlir::VectorType>(from_type).getElementType();
			mlir::Type to_element = llvm::cast<mlir::VectorType>(target).getElementType();
			const bool from_integer = llvm::isa<mlir::IntegerType>(from_element);
			const bool to_integer = llvm::isa<mlir::IntegerType>(to_element);
			const unsigned from_width = from_element.getIntOrFloatBitWidth();
			const unsigned to_width = to_element.getIntOrFloatBitWidth();
			if (from_integer && to_integer) {
				if (to_width > from_width) {
					return is_signed(from_lane) ? static_cast<mlir::Value>(LLVM::SExtOp::create(b, l, target, v))
						: static_cast<mlir::Value>(LLVM::ZExtOp::create(b, l, target, v));
				}
				return to_width < from_width ? static_cast<mlir::Value>(LLVM::TruncOp::create(b, l, target, v)) : v;
			}
			if (!from_integer && !to_integer) {
				return from_width < to_width ? static_cast<mlir::Value>(LLVM::FPExtOp::create(b, l, target, v))
					: static_cast<mlir::Value>(LLVM::FPTruncOp::create(b, l, target, v));
			}
			if (from_integer) {
				return integer_to_float(generator, target, v, is_signed(from_lane));
			}
			return saturated_to_integer(generator, target, v, is_signed(to_lane));
		}
		if (llvm::isa<mlir::IntegerType>(from_type) && llvm::isa<mlir::IntegerType>(target)) {
			const unsigned from_width = from_type.getIntOrFloatBitWidth();
			const unsigned to_width = target.getIntOrFloatBitWidth();
			if (from_width == 1) {
				return LLVM::ZExtOp::create(b, l, target, v);
			}
			if (to_width == 1) {
				return LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::ne, v, constant_int(generator, from_type, 0));
			}
			if (to_width > from_width) {
				return is_signed(from) ? static_cast<mlir::Value>(LLVM::SExtOp::create(b, l, target, v))
					: static_cast<mlir::Value>(LLVM::ZExtOp::create(b, l, target, v));
			}
			return LLVM::TruncOp::create(b, l, target, v);
		}
		if (llvm::isa<mlir::FloatType>(from_type) && llvm::isa<mlir::FloatType>(target)) {
			return from_type.getIntOrFloatBitWidth() < target.getIntOrFloatBitWidth()
				? static_cast<mlir::Value>(LLVM::FPExtOp::create(b, l, target, v))
				: static_cast<mlir::Value>(LLVM::FPTruncOp::create(b, l, target, v));
		}
		if (llvm::isa<mlir::IntegerType>(from_type) && llvm::isa<mlir::FloatType>(target)) {
			return integer_to_float(generator, target, v, is_signed(from));
		}
		if (llvm::isa<mlir::FloatType>(from_type) && llvm::isa<mlir::IntegerType>(target)) {
			return saturated_to_integer(generator, target, v, is_signed(to));
		}
		if (llvm::isa<LLVM::LLVMPointerType>(from_type) && llvm::isa<mlir::IntegerType>(target)) {
			return LLVM::PtrToIntOp::create(b, l, target, v);
		}
		if (llvm::isa<mlir::IntegerType>(from_type) && llvm::isa<LLVM::LLVMPointerType>(target)) {
			return LLVM::IntToPtrOp::create(b, l, target, v);
		}
		// Different layouts of the same bytes: reinterpret them
		if (in_function(generator)) {
			mlir::Value slot = make_slot(generator, from->size >= to->size ? from : to);
			store(generator, v, slot);
			return load(generator, to, slot);
		}
		return v;
	}

	// ---------------------------------------------------------------------------------------------
	// Control flow

	static Emitted emit_expression(Generator& generator, ast::Node* node, TypeInfo* expected);
	static bool emit_statement(Generator& generator, ast::Node* statement);
	static mlir::Location source_location(Generator& generator, const ast::Node* node);
	static bool emit_block(Generator& generator, ast::Node* block, mlir::Value result_slot, TypeInfo* result_type);

	// An expression's value, converted to the type it's used as.
	// Whether a value of type from becomes a view of it as type to: a static array as a view.
	static bool is_array_to_view(TypeInfo const* from, TypeInfo const* to) {
		from = from != nullptr ? base(from) : nullptr;
		to = to != nullptr ? base(to) : nullptr;
		return from != nullptr && to != nullptr && TypeInfoVariant::ARRAY == from->variant && TypeInfoVariant::ARRAY == to->variant
			&& ArrayType::STATIC == static_cast<TypeInfoArray const*>(from)->array_type
			&& ArrayType::VIEW == static_cast<TypeInfoArray const*>(to)->array_type;
	}

	/*
	 * What was emitted, as type. A static array that has an address becomes a view of the array
	 * itself, not of a copy: changes through the view reach it, and a large constant isn't copied.
	 */
	static mlir::Value convert_emitted(Generator& generator, const Emitted& emitted, TypeInfo* type) {
		// A variant without values written as Union.Variant, like a block's last expression
		if (ValueKind::VARIANT == emitted.kind) {
			return convert(generator, make_variant(generator, emitted.type, emitted.variant, {}, {}), emitted.type, type);
		}
		if (ValueKind::TYPE == emitted.kind) {
			return convert(generator, value_of(generator, emitted), BUILTIN_type, type);
		}
		/*
		 * In a constant's value, only another constant whole has an address, its global's; in a field's default, only
		 * a constant, whole or part of it, has one that isn't in the frame
		 */
		const auto stays = [&]() {
			mlir::Value address = emitted.address;
			while (in_field_default(generator) && address.getDefiningOp<LLVM::GEPOp>()) {
				address = address.getDefiningOp<LLVM::GEPOp>().getBase();
			}
			return static_cast<bool>(address.getDefiningOp<LLVM::AddressOfOp>());
		};
		const bool changes = is_array_to_view(emitted.type, type) && static_cast<TypeInfoArray const*>(base(type))->is_mutable;
		if (emitted.address && is_array_to_view(emitted.type, type)
			&& ((in_function(generator) && !in_field_default(generator)) || (stays() && !changes))) {
			return make_view(generator, constant_int(generator, usize_type(generator),
				static_cast<int64_t>(static_cast<TypeInfoArray const*>(base(emitted.type))->count)), emitted.address);
		}
		return convert(generator, value_of(generator, emitted), emitted.type, type);
	}

	/*
	 * Store what was emitted, as type, at address. A large value that's already in memory, of the
	 * same type, is copied with memmove (it may be the same place), which LLVM handles far better
	 * than loading and storing it whole.
	 */
	static void store_emitted(Generator& generator, const Emitted& emitted, TypeInfo* type, mlir::Value address,
		const ast::Node* where = nullptr) {

		// A relative pointer's place: what the pointer given points to, relative to it (docs/types.md, Relative Pointers)
		if (type != nullptr && relative_pointer_of(type) != nullptr) {
			mlir::Value pointer = ValueKind::NULL_VALUE == emitted.kind ? zero_of(generator, pointer_type(generator)) : value_of(generator, emitted);
			write_relative(generator, type, pointer, address, where);
			return;
		}
		if (emitted.address && in_function(generator) && type != nullptr && emitted.type != nullptr
			&& base(emitted.type) == base(type) && type->size > LARGEST_WHOLE_STORE) {
			LLVM::MemmoveOp::create(generator.builder, generator.loc, address, emitted.address,
				constant_int(generator, usize_type(generator), static_cast<int64_t>(type->size)), false);
			return;
		}
		store(generator, convert_emitted(generator, emitted, type), address);
	}

	static mlir::Value emit_as(Generator& generator, ast::Node* node, TypeInfo* type) {
		Emitted emitted;
		/*
		 * A literal in a field's default that's pointed to: made as a constant's value is, without the frame's memory,
		 * so it can be in a global (constant_copy)
		 */
		if (in_field_default(generator) && in_function(generator)
			&& (ast::NodeType::ARRAY_LITERAL == node->node_type || ast::NodeType::STRUCT_LITERAL == node->node_type)
			&& (is_variant(type, TypeInfoVariant::ANY) || (is_variant(type, TypeInfoVariant::ARRAY)
				&& ArrayType::VIEW == static_cast<TypeInfoArray const*>(base(type))->array_type))) {
			mlir::Block* entry = generator.state->entry;
			generator.state->entry = nullptr;
			emitted = emit_expression(generator, node, type);
			generator.state->entry = entry;
		}
		else {
			emitted = emit_expression(generator, node, type);
		}
		if (ValueKind::VARIANT == emitted.kind) {
			return make_variant(generator, emitted.type, emitted.variant, {}, {});
		}
		return convert_emitted(generator, emitted, type);
	}

	static mlir::Value boolean(Generator& generator, bool truth) {
		return constant_int(generator, llvm_type(generator, BUILTIN_bool), truth ? 1 : 0);
	}

	// A condition, as an i1.
	/*
	 * What a condition is when #is_compile_time decides it, like #is_compile_time && !allowed():
	 * an if's other branch isn't generated, so compile-time code can call what only works there,
	 * and run-time code what only works there. None if it depends on anything else.
	 */
	static std::optional<bool> known_condition(Generator& generator, const ast::Node* node) {
		if (node == nullptr) {
			return std::nullopt;
		}
		const ast::NodeType type = node->node_type;
		if (ast::NodeType::PAREN_GROUP == type && node->children.size() == 1) {
			return known_condition(generator, node->children[0]);
		}
		if (ast::NodeType::DIRECTIVE == type && is_text(node->value.value, "#is_compile_time")) {
			return generator.compile_time;
		}
		const TokenType op = node->value.type;
		if (ast::NodeType::UNARY_OPERATOR == type && TokenType::OPERATOR_NOT == op && node->children.size() == 1) {
			std::optional<bool> operand = known_condition(generator, node->children[0]);
			return operand.has_value() ? std::optional<bool>(!*operand) : std::nullopt;
		}
		if (ast::NodeType::BINARY_OPERATOR == type && node->children.size() == 2
			&& (TokenType::OPERATOR_AND == op || TokenType::OPERATOR_OR == op)) {
			const std::optional<bool> left = known_condition(generator, node->children[0]);
			const std::optional<bool> right = known_condition(generator, node->children[1]);
			// Either side decides an && that's false or an || that's true
			const bool decides = TokenType::OPERATOR_OR == op;
			if ((left.has_value() && *left == decides) || (right.has_value() && *right == decides)) {
				return decides;
			}
			if (left.has_value() && right.has_value()) {
				return !decides;
			}
		}
		return std::nullopt;
	}

	static mlir::Value emit_condition(Generator& generator, ast::Node* node) {
		mlir::Value v = emit_as(generator, node, BUILTIN_bool);
		if (v.getType().getIntOrFloatBitWidth() == 1) {
			return v;
		}
		return LLVM::ICmpOp::create(generator.builder, generator.loc, LLVM::ICmpPredicate::ne, v,
			constant_int(generator, v.getType(), 0));
	}

	static mlir::Value negate(Generator& generator, mlir::Value condition) {
		return LLVM::XOrOp::create(generator.builder, generator.loc, condition, boolean(generator, true));
	}

	/*
	 * Structured control flow, built in place: a region of a new op, filled by a function, then
	 * ended with hmir.end unless the function ended it already (and says so).
	 */
	static void fill_region(Generator& generator, mlir::Region& region, const std::function<bool()>& fill) {
		mlir::OpBuilder::InsertionGuard guard(generator.builder);
		mlir::Block* block = generator.builder.createBlock(&region);
		generator.builder.setInsertionPointToStart(block);
		if (!fill()) {
			::hmir::HemeraEndOp::create(generator.builder, generator.loc);
		}
	}

	// if condition { then } else { otherwise }, without an else if otherwise is empty.
	static void emit_if(Generator& generator, mlir::Value condition, const std::function<bool()>& then,
		const std::function<bool()>& otherwise) {

		auto op = ::hmir::HemeraIfOp::create(generator.builder, generator.loc, condition);
		fill_region(generator, op.getThenRegion(), then);
		if (otherwise) {
			fill_region(generator, op.getElseRegion(), otherwise);
		}
	}

	static void emit_scope(Generator& generator, const std::function<bool()>& body) {
		auto op = ::hmir::HemeraScopeOp::create(generator.builder, generator.loc);
		fill_region(generator, op.getBodyRegion(), body);
	}

	// A loop or switch: break and continue count it.
	static void emit_loop(Generator& generator, bool continues, const std::function<bool()>& body) {
		auto op = ::hmir::HemeraLoopOp::create(generator.builder, generator.loc);
		generator.state->breakables.push_back({ continues });
		fill_region(generator, op.getBodyRegion(), body);
		generator.state->breakables.pop_back();
	}

	// break: leaves depth loops and switches.
	static void emit_break(Generator& generator, uint64_t depth) {
		// depth counts loops and switches; the hmir.loops between them include compute blocks', which it passes
		uint64_t passed = 0;
		uint64_t counted = 0;
		for (auto each = generator.state->breakables.rbegin(); each != generator.state->breakables.rend() && counted < depth; ++each) {
			++passed;
			if (!each->computes) {
				++counted;
			}
		}
		::hmir::HemeraBreakOp::create(generator.builder, generator.loc, passed);
	}

	// How many loops and switches the statement being generated is in, for break all.
	static uint64_t loops_and_switches(Generator& generator) {
		uint64_t count = 0;
		for (const Breakable& each : generator.state->breakables) {
			count += each.computes ? 0 : 1;
		}
		return count;
	}

	// give x: x as the innermost compute block's type, into its slot, and that block left.
	static void emit_give(Generator& generator, ast::Node* statement) {
		uint64_t passed = 0;
		for (auto each = generator.state->breakables.rbegin(); each != generator.state->breakables.rend(); ++each) {
			++passed;
			if (each->computes) {
				if (!statement->children.empty()) {
					store(generator, emit_as(generator, statement->children[0], each->type), each->slot);
				}
				::hmir::HemeraBreakOp::create(generator.builder, generator.loc, passed);
				return;
			}
		}
	}

	// compute[T] { ... }: its block, in a loop that give leaves, and the value given.
	static Emitted emit_compute(Generator& generator, ast::Node* node) {
		TypeInfo* type = type_at(generator, node, nullptr);
		mlir::Value slot = make_slot(generator, type);
		auto op = ::hmir::HemeraLoopOp::create(generator.builder, generator.loc);
		Breakable compute{ false };
		compute.computes = true;
		compute.slot = slot;
		compute.type = type;
		generator.state->breakables.push_back(compute);
		fill_region(generator, op.getBodyRegion(), [&]() {
			// Every path gives or leaves, as checking found; one that doesn't would loop, so it leaves too
			if (!emit_block(generator, node->children[1], mlir::Value(), nullptr)) {
				::hmir::HemeraBreakOp::create(generator.builder, generator.loc, 1);
			}
			return true;
		});
		generator.state->breakables.pop_back();
		return value(load(generator, type, slot), type);
	}

	// continue: the innermost loop, past any switches inside it.
	static void emit_continue(Generator& generator) {
		uint64_t depth = 0;
		for (auto each = generator.state->breakables.rbegin(); each != generator.state->breakables.rend(); ++each) {
			++depth;
			if (each->continues) {
				break;
			}
		}
		::hmir::HemeraContinueOp::create(generator.builder, generator.loc, depth);
	}

	// return, with the function's results: one, or a struct of several, or written where the caller said.
	static void emit_return(Generator& generator, const std::vector<mlir::Value>& values) {
		mlir::Value result = values.size() == 1 ? values[0] : mlir::Value();
		if (values.size() > 1) {
			result = LLVM::UndefOp::create(generator.builder, generator.loc, results_type(generator, generator.state->type));
			for (size_t i = 0; i < values.size(); ++i) {
				result = insert(generator, result, values[i], { static_cast<int64_t>(i) });
			}
		}
		if (generator.state->result_pointer && result) {
			store(generator, result, generator.state->result_pointer);
			::hmir::HemeraReturnOp::create(generator.builder, generator.loc, mlir::ValueRange{});
			return;
		}
		if (result) {
			::hmir::HemeraReturnOp::create(generator.builder, generator.loc, mlir::ValueRange{ result });
			return;
		}
		::hmir::HemeraReturnOp::create(generator.builder, generator.loc, mlir::ValueRange{});
	}

	// ---------------------------------------------------------------------------------------------
	// Names

	// A constant's value, generated where it's used from its value's expression, as type.
	// ---------------------------------------------------------------------------------------------
	// Compile-time execution (docs/compilation.md, Compile-Time Execution): what an evaluation reaches is
	// generated into a module of its own, compiled for this machine and run, and its result becomes a constant

	static void generate_function(Generator& generator, Declaration* declaration);
	static void finish_module(Generator& generator);
	static void describe_local(Generator& generator, const ast::Node* name, TypeInfo const* type, mlir::Value address,
		unsigned arg = 0);
	static mlir::Value constant_global(Generator& generator, mlir::Type type, size_t alignment, const std::string& name,
		const std::function<mlir::Value()>& build);
	static mlir::Value dense_integer_array(Generator& generator, mlir::Type array_type, mlir::Type element_type,
		const std::vector<mlir::Value>& elements);
	static mlir::Value assembly(Generator& generator, mlir::Type result, const std::vector<mlir::Value>& operands,
		std::string_view text, std::string_view constraints);
	static mlir::Value convert(Generator& generator, mlir::Value v, TypeInfo const* from, TypeInfo const* to);

	// The C function compile-time code is entered through, with a pointer to where its result goes.
	constexpr std::string_view COMPILE_TIME_ENTRY = "hemera.compile_time";

	// The options compile-time code is generated with: the target's choices, compiled for this machine.
	static void set_host_options(Options& host, const Options& target) {
#if !defined(_WIN32)
		host.os = OSType::Linux;
		host.environment = EnvironmentType::GNU;
		host.object_format = ObjectFormatType::ELF;
#endif
		host.input = target.input;
		// What compile-time code asks the compiler about the program being compiled
		host.settings = target.settings;
		host.allow_run = target.allow_run;
		host.output_name = "compile_time";
		host.entry = "";
		host.startup_code = false;
	}

	// Whether a constant's value calls a function, so it's worked out by running it.
	static bool needs_execution(Declaration* declaration) {
		if (declaration->checked == nullptr) {
			return false;
		}
		for (const auto& [node, found] : declaration->checked->nodes) {
			if (found.called != nullptr || (declaration->checked->is_node(node) && ast::NodeType::DIRECTIVE == node->node_type
				&& is_text(node->value.value, "#run"))) {
				return true;
			}
		}
		return false;
	}

	static uint64_t read_unsigned(const uint8_t* bytes, size_t size) {
		uint64_t value = 0;
		std::memcpy(&value, bytes, std::min<size_t>(size, sizeof(value)));
		return value;
	}

	// Whether a struct is base/compiler's Code, which only compile-time code can have (docs/compilation.md, Code Values).
	static bool is_code_struct(Generator& generator, TypeInfoStruct const* structure) {
		if (structure->name == nullptr || *structure->name != "Code") {
			return false;
		}
		std::scoped_lock<std::mutex> lock(generator.program->names.mutex);
		auto iter = generator.program->names.declarations.find(std::make_pair(intern(std::format("{}compiler", BASE_PACKAGE_PREFIX)),
			intern(std::string("Code"))));
		return iter != generator.program->names.declarations.end() && iter->second->type_value != nullptr
			&& base(iter->second->type_value) == structure;
	}

	/*
	 * Copy what a value of type at data points to, into value.pointed, at the offset in value.bytes of each
	 * pointer, so it outlives the compiled code. Strings and views are copied; any other pointer must be null.
	 */
	static bool capture_pointed(Generator& generator, TypeInfo const* type, const uint8_t* data, size_t offset,
		CompileTimeValue& value, const ast::Node* where) {

		type = base(type);
		const TypeInfoVariant variant = type->variant;
		const uint8_t* at = data + offset;
		auto refuse = [&](std::string_view what) {
			unsupported(generator, where, std::format("{} can't be the result of compile-time code, since what it points to "
				"doesn't exist in the program", what));
			return false;
		};
		if (TypeInfoVariant::INTEGER == variant || TypeInfoVariant::ENUM == variant || TypeInfoVariant::CHAR == variant
			|| TypeInfoVariant::BOOLEAN == variant || TypeInfoVariant::FLOAT == variant || TypeInfoVariant::COMPLEX == variant
			|| TypeInfoVariant::QUATERNION == variant || TypeInfoVariant::VOID == variant) {
			return true;
		}
		/*
		 * A type value: its description is the compiler's, which knows the type it describes, so the
		 * program's constant can be that type's own (constant_from)
		 */
		if (TypeInfoVariant::TYPE == variant) {
			uint64_t address = 0;
			std::memcpy(&address, at, sizeof(address));
			const auto& described = compile_time_data(generator.program).described_types();
			return address == 0 || described.contains(static_cast<uintptr_t>(address)) || refuse("a type the compiler doesn't know");
		}
		if (TypeInfoVariant::STRUCT == variant) {
			auto structure = static_cast<TypeInfoStruct const*>(type);
			if (is_code_struct(generator, structure)) {
				return refuse("a compiler.Code");
			}
			if (structure->is_union) {
				return !type->contains_pointers || refuse("a #union struct holding a pointer");
			}
			for (const StructMember& member : structure->members) {
				if (!capture_pointed(generator, member.member_type, data, offset + member.offset, value, where)) {
					return false;
				}
			}
			return true;
		}
		if (TypeInfoVariant::ARRAY == variant) {
			auto array = static_cast<TypeInfoArray const*>(type);
			if (ArrayType::STATIC == array->array_type) {
				for (size_t i = 0; i < array->count; ++i) {
					if (!capture_pointed(generator, array->element_type, data, offset + i * array->element_type->size, value, where)) {
						return false;
					}
				}
				return true;
			}
			const uint64_t count = read_unsigned(at, 8);
			const uint8_t* elements = reinterpret_cast<const uint8_t*>(read_unsigned(at + 8, 8));
			if (ArrayType::DYNAMIC == array->array_type) {
				return elements == nullptr || refuse("a dynamic array");
			}
			if (elements == nullptr || count == 0) {
				return true;
			}
			CompileTimeValue& copied = value.pointed[offset + 8];
			copied.bytes.assign(elements, elements + count * array->element_type->size);
			for (size_t i = 0; i < count; ++i) {
				if (!capture_pointed(generator, array->element_type, copied.bytes.data(), i * array->element_type->size, copied, where)) {
					return false;
				}
			}
			return true;
		}
		if (TypeInfoVariant::STRING == variant) {
			const bool raw = static_cast<TypeInfoString const*>(type)->is_raw;
			const size_t pointer_offset = raw ? 0 : 8;
			const char* text = reinterpret_cast<const char*>(read_unsigned(at + pointer_offset, 8));
			if (text == nullptr) {
				return true;
			}
			const size_t count = raw ? std::strlen(text) : read_unsigned(at, 8);
			value.pointed[offset + pointer_offset].bytes.assign(text, text + count);
			return true;
		}
		if (TypeInfoVariant::UNION == variant) {
			auto union_type = static_cast<TypeInfoUnion const*>(type);
			if (union_type->null_is_none) {
				return read_unsigned(at, 8) == 0 || refuse("a pointer");
			}
			return !type->contains_pointers || refuse("a union holding pointers");
		}
		// Pointers, functions, types and anys: only null can leave compile time
		return read_unsigned(at, 8) == 0 || refuse(std::format("a value of type {}", to_string(type)));
	}

	static mlir::Value constant_number(Generator& generator, mlir::Type type, const uint8_t* bytes, size_t size);

	/*
	 * A union's value, a tagged one or a #union struct, of llvm, its pieces (piece_layout), each read from its bytes at
	 * bytes; a pointer's null, as capture_pointed makes sure it is.
	 */
	static mlir::Value pieces_from_bytes(Generator& generator, mlir::Type llvm, TypeInfo const* type, const uint8_t* bytes) {
		mlir::Value result = zero_of(generator, llvm);
		const std::vector<mlir::Type> types = element_types(llvm);
		const std::vector<std::pair<size_t, size_t>> pieces = piece_layout(type->size);
		for (size_t i = 0; i < types.size() && i < pieces.size(); ++i) {
			if (!mlir::isa<LLVM::LLVMPointerType>(types[i])) {
				result = insert(generator, result, constant_number(generator, types[i], bytes + pieces[i].first, pieces[i].second),
					{ static_cast<int64_t>(i) });
			}
		}
		return result;
	}

	static mlir::Value constant_number(Generator& generator, mlir::Type type, const uint8_t* bytes, size_t size) {
		llvm::APInt bits(static_cast<unsigned>(size * 8), 0);
		for (size_t i = 0; i < size; ++i) {
			bits.insertBits(llvm::APInt(8, bytes[i]), static_cast<unsigned>(i * 8));
		}
		if (auto floating = mlir::dyn_cast<mlir::FloatType>(type)) {
			return LLVM::ConstantOp::create(generator.builder, generator.loc, type,
				generator.builder.getFloatAttr(type, llvm::APFloat(floating.getFloatSemantics(), bits)));
		}
		const unsigned width = type.getIntOrFloatBitWidth();
		return LLVM::ConstantOp::create(generator.builder, generator.loc, type,
			generator.builder.getIntegerAttr(type, width == 1 ? llvm::APInt(1, bits.isZero() ? 0 : 1) : bits.zextOrTrunc(width)));
	}

	/*
	 * count numbers of element, from bytes, as one dense constant of array_type, or nothing if element isn't a
	 * number. Inserting each element instead has LLVM fold the whole array again for every one, which takes
	 * seconds for a table of thousands.
	 */
	static mlir::Value dense_numbers(Generator& generator, mlir::Type array_type, TypeInfo const* element, const uint8_t* bytes,
		size_t count) {

		mlir::Type lane = llvm_type(generator, element);
		element = base(element);
		const TypeInfoVariant variant = element->variant;
		const bool number = TypeInfoVariant::INTEGER == variant || TypeInfoVariant::ENUM == variant || TypeInfoVariant::CHAR == variant
			|| TypeInfoVariant::FLOAT == variant;
		if (!number || count == 0 || !lane.isIntOrFloat() || lane.getIntOrFloatBitWidth() != element->size * 8) {
			return mlir::Value();
		}
		auto tensor = mlir::RankedTensorType::get({ static_cast<int64_t>(count) }, lane);
		auto data = mlir::DenseElementsAttr::getFromRawBuffer(tensor,
			llvm::ArrayRef<char>(reinterpret_cast<const char*>(bytes), count * element->size));
		return LLVM::ConstantOp::create(generator.builder, generator.loc, array_type, data);
	}

	// The value of type at offset in value, as a constant in generator's module.
	static mlir::Value constant_from(Generator& generator, TypeInfo const* type, const CompileTimeValue& value, size_t offset) {
		mlir::Type llvm = llvm_type(generator, type);
		type = base(type);
		const TypeInfoVariant variant = type->variant;
		const uint8_t* at = value.bytes.data() + offset;
		if (TypeInfoVariant::INTEGER == variant || TypeInfoVariant::ENUM == variant || TypeInfoVariant::CHAR == variant
			|| TypeInfoVariant::BOOLEAN == variant || TypeInfoVariant::FLOAT == variant) {
			return constant_number(generator, llvm, at, type->size);
		}
		// A type value from compile-time code: the description of the type it is, in the program
		if (TypeInfoVariant::TYPE == variant) {
			uint64_t address = 0;
			std::memcpy(&address, at, sizeof(address));
			const auto& described = compile_time_data(generator.program).described_types();
			auto found = described.find(static_cast<uintptr_t>(address));
			return found != described.end() ? type_descriptor(generator, found->second) : zero_of(generator, llvm);
		}
		if (TypeInfoVariant::MATRIX == variant) {
			auto matrix = static_cast<TypeInfoMatrix const*>(type);
			const size_t count = matrix->rows * matrix->columns;
			if (mlir::Value dense = dense_numbers(generator, llvm, matrix->element_type, at, count)) {
				return dense;
			}
			mlir::Value result = zero_of(generator, llvm);
			for (size_t i = 0; i < count; ++i) {
				result = insert(generator, result, constant_from(generator, matrix->element_type, value, offset + i * matrix->element_type->size),
					{ static_cast<int64_t>(i) });
			}
			return result;
		}
		if (TypeInfoVariant::COMPLEX == variant || TypeInfoVariant::QUATERNION == variant) {
			auto composite = static_cast<TypeInfoComposite const*>(type);
			mlir::Value result = zero_of(generator, llvm);
			mlir::Type part = llvm_type(generator, composite->part_type);
			for (size_t i = 0; i < composite->parts; ++i) {
				result = insert(generator, result, constant_number(generator, part, at + i * composite->part_size, composite->part_size),
					{ static_cast<int64_t>(i) });
			}
			return result;
		}
		if (TypeInfoVariant::STRUCT == variant) {
			auto structure = static_cast<TypeInfoStruct const*>(type);
			if (structure->is_union) {
				return pieces_from_bytes(generator, llvm, type, at);
			}
			mlir::Value result = zero_of(generator, llvm);
			const std::vector<int64_t> elements = generator.member_elements[structure];
			for (size_t i = 0; i < structure->members.size(); ++i) {
				const StructMember& member = structure->members[i];
				result = insert(generator, result, constant_from(generator, member.member_type, value, offset + member.offset), { elements[i] });
			}
			return result;
		}
		if (TypeInfoVariant::ARRAY == variant) {
			auto array = static_cast<TypeInfoArray const*>(type);
			if (ArrayType::STATIC == array->array_type) {
				if (mlir::Value dense = dense_numbers(generator, llvm, array->element_type, at, array->count)) {
					return dense;
				}
				mlir::Value result = zero_of(generator, llvm);
				for (size_t i = 0; i < array->count; ++i) {
					result = insert(generator, result, constant_from(generator, array->element_type, value, offset + i * array->element_type->size),
						{ static_cast<int64_t>(i) });
				}
				return result;
			}
			auto pointed = value.pointed.find(offset + 8);
			if (ArrayType::DYNAMIC == array->array_type || pointed == value.pointed.end()) {
				return zero_of(generator, llvm);
			}
			const CompileTimeValue& elements = pointed->second;
			const size_t count = elements.bytes.size() / std::max<size_t>(array->element_type->size, 1);
			mlir::Type array_type = LLVM::LLVMArrayType::get(llvm_type(generator, array->element_type), count);
			mlir::Value data = constant_global(generator, array_type, std::max<size_t>(array->element_type->alignment, 1),
				std::format("compile_time.{}", generator.compile_time_globals++), [&]() {
					if (mlir::Value dense = dense_numbers(generator, array_type, array->element_type, elements.bytes.data(), count)) {
						return dense;
					}
					mlir::Value result = zero_of(generator, array_type);
					for (size_t i = 0; i < count; ++i) {
						result = insert(generator, result, constant_from(generator, array->element_type, elements, i * array->element_type->size),
							{ static_cast<int64_t>(i) });
					}
					return result;
				});
			return make_view(generator, constant_int(generator, usize_type(generator), static_cast<int64_t>(count)), data);
		}
		if (TypeInfoVariant::STRING == variant) {
			const bool raw = static_cast<TypeInfoString const*>(type)->is_raw;
			const size_t pointer_offset = raw ? 0 : 8;
			auto pointed = value.pointed.find(offset + pointer_offset);
			mlir::Value data = pointed == value.pointed.end() ? zero_of(generator, pointer_type(generator))
				: string_bytes(generator, std::string(pointed->second.bytes.begin(), pointed->second.bytes.end()));
			if (raw) {
				return data;
			}
			return make_view(generator, constant_number(generator, usize_type(generator), at, 8), data);
		}
		if (TypeInfoVariant::UNION == variant && !static_cast<TypeInfoUnion const*>(type)->null_is_none) {
			return pieces_from_bytes(generator, llvm, type, at);
		}
		// Pointers, functions, types, anys and optional pointers, which capture_pointed made sure are null
		return zero_of(generator, llvm);
	}

	/*
	 * Run node at compile time, an expression checked in checked (the body or constant it's in), and capture its
	 * value as type, or just run it when type is null. Reports why not and returns false if it can't be run.
	 */
	// One piece of compile-time code in a run, and where its value goes (none for code run for its effects).
	struct CompileTimeItem {
		ast::Node* node;
		TypeInfo* type;
		CheckedBody* checked;
		Declaration* declaration;
		CompileTimeValue* result;
		// Code to generate instead of node's, like a constraint's call (run_constraint_evaluation)
		std::function<void(Generator&)> emit = nullptr;
		/*
		 * Where to say whether its value could be kept, for a run that goes on without the values that can't,
		 * like one holding a function (constant_values). Without it, one that can't fails the run.
		 */
		bool* captured = nullptr;
	};

	static LLVM::LLVMFuncOp compiler_function(Generator& generator, const char* symbol, mlir::Type result,
		const std::vector<mlir::Type>& parameters);
	static void compiler_service(const char* name, int64_t name_count, uint8_t* result, uint8_t* const* arguments,
		int64_t count, const uint8_t* context, const char* file, int64_t file_count);
	constexpr const char* COMPILER_SERVICE_SYMBOL = "hemera.compiler_service";

	// Whether a file is in the input package, the build package when building one, which permissions are for.
	static bool in_input_package(const std::string& file, const Options& options) {
		return std::string_view(file).starts_with(options.input.string());
	}

	// What compile-time code's calls to base/compiler reach (compiler_service), while it runs.
	struct ServiceScope {
		ProgramInfo* program;
		const Options* options;
		// The program PackageInfo records describe, and its options: a target's during its checks
		ProgramInfo* reflected = nullptr;
		const Options* reflected_options = nullptr;
		/*
		 * Whether the build package started this run: its own #run code, or a step or check it registered. Only
		 * such a run is given the command line's permissions, with all the code it calls (docs/compilation.md,
		 * Compile-Time Permissions).
		 */
		bool build_started = false;
		// While a constraint runs, where its requirements say what isn't satisfied (docs/types.md, Constraints)
		std::vector<std::string>* unsatisfied = nullptr;
		// Each require_any being run: where its failures start, then where each alternative's ended
		std::vector<std::vector<size_t>> alternatives = {};
		/*
		 * The trees the Code this run made hold, by handle less one (docs/compilation.md, Code Values): numbered
		 * within the run, so a handle doesn't depend on what ran meanwhile on other threads.
		 */
		std::vector<const ast::Node*> codes = {};
		// One of base/compiler's code functions reported why it couldn't make code
		bool code_reported = false;
		/*
		 * Functions of the program reflection was asked to describe before their types were resolved, which other
		 * threads may still be doing: what it wrote of them was partial, so the run is done again once they are
		 */
		std::vector<Declaration*> unresolved = {};
		// What compiler.report_error and report_warning reported, held until the run is known to count
		struct Report {
			bool error;
			std::string file;
			uint32_t line;
			uint16_t column;
			std::string message;
			// compiler.report's prefix and code, or empty for report_error's and report_warning's, which have the compiler's
			std::string prefix = {};
			std::string code = {};
		};
		std::vector<Report> reports = {};
	};
	static thread_local ServiceScope* service_scope = nullptr;

	// Report what compile-time code reported during a run that counts, as compiler.report_error and report_warning do.
	static void report_held(const ServiceScope& scope) {
		for (const ServiceScope::Report& report : scope.reports) {
			if (!report.code.empty()) {
				report_coded(report.error, report.prefix, report.code, report.file, report.line, report.column, report.message);
			}
			else if (report.error) {
				report_error(ErrorCode::E4029, report.file, report.line, report.column, report.message);
			}
			else {
				report_warning(WarningCode::W4001, report.file, report.line, report.column, report.message);
			}
		}
	}

	/*
	 * Run compile-time code, each item in turn in one run, capturing each one's value. When unchecked is given,
	 * functions and constants it reaches that aren't checked yet are listed there instead, and nothing runs.
	 * Reports why not and returns false if it can't be run.
	 */
	/*
	 * The start of code the compiler enters, like a run's entry: a carrier block, loaded, and
	 * runtime.COMPILE_TIME_CONTEXT, which the compiler's services are reached through. The context's slot, or
	 * nothing if base/runtime isn't there.
	 */
	static mlir::Value enter_compile_time(Generator& compiled, const ast::Node* where) {
		Declaration* carrier_declaration = base_declaration_named(compiled, "runtime", "CarrierBlock");
		Declaration* context_declaration = base_declaration_named(compiled, "runtime", "Context");
		Declaration* compile_time_context = base_declaration_named(compiled, "runtime", "COMPILE_TIME_CONTEXT");
		if (carrier_declaration == nullptr || context_declaration == nullptr || compile_time_context == nullptr) {
			unsupported(compiled, where, "base/runtime isn't available for compile-time code");
			return mlir::Value();
		}
		mlir::Value carrier = make_slot(compiled, carrier_declaration->type_value);
		store_zero(compiled, carrier_declaration->type_value, carrier);
		assembly(compiled, mlir::Type(), { carrier }, "movq $0, %r14", "r,~{memory}");
		mlir::Value context = make_slot(compiled, context_declaration->type_value);
		store(compiled, emit_constant_value(compiled, compile_time_context, context_declaration->type_value, where), context);
		return context;
	}

	// The program's compile-time library (middle_end/jit.h), made the first time code runs.
	static CompileTimeLibrary& compile_time_library(ProgramInfo* program) {
		std::scoped_lock<std::mutex> lock(program->compile_time_library_mutex);
		if (program->compile_time_library == nullptr) {
			program->compile_time_library = new_compile_time_library();
		}
		return *static_cast<CompileTimeLibrary*>(program->compile_time_library.get());
	}

	static bool run_items(Generator& generator, std::vector<CompileTimeItem>& items, std::vector<Declaration*>* unchecked,
		bool quiet = false, std::vector<std::string>* unsatisfied = nullptr) {
		// Compile-time code can run before the program is generated, which loads these otherwise
		generator.program->context->loadDialect<LLVM::LLVMDialect>();
		generator.program->context->loadDialect<::hmir::HemeraDialect>();
		Options options;
		set_host_options(options, *generator.options);
		mlir::ModuleOp module = mlir::ModuleOp::create(generator.loc, "compile_time");
		Generator compiled(generator.program, module);
		compiled.options = &options;
		compiled.input_package = generator.input_package;
		compiled.compile_time = true;
		compiled.target_os = generator.compile_time ? generator.target_os : generator.options->os;
		compiled.program_options = generator.compile_time ? generator.program_options : generator.options;
		compiled.links.library = &compile_time_library(generator.program);
		// Quietly: anything that can't be generated just fails the run, like a constant reflection can't show
		std::vector<Declaration*> ignored;
		if (quiet && unchecked == nullptr) {
			unchecked = &ignored;
		}
		compiled.collecting = unchecked != nullptr;
		Declaration* first_declaration = items[0].declaration;
		compiled.file_path = first_declaration != nullptr ? file_path_of(first_declaration->package_path, first_declaration->file_name)
			: current_file(generator);
		ast::Node* first = items[0].node != nullptr ? items[0].node
			: items[0].declaration != nullptr ? items[0].declaration->node : nullptr;
		{
			mlir::OpBuilder::InsertionGuard guard(compiled.builder);
			compiled.builder.setInsertionPointToEnd(module.getBody());
			// Its argument: where each item's value goes
			auto body = LLVM::LLVMFuncOp::create(compiled.builder, compiled.loc, COMPILE_TIME_ENTRY,
				LLVM::LLVMFunctionType::get(LLVM::LLVMVoidType::get(compiled.context), { pointer_type(compiled) }));
			mlir::Block* entry = body.addEntryBlock(compiled.builder);
			compiled.builder.setInsertionPointToEnd(entry);
			FunctionState state;
			state.declaration = first_declaration;
			state.checked = items[0].checked;
			state.entry = entry;
			compiled.state = &state;
			mlir::Value context = enter_compile_time(compiled, first);
			if (!context) {
				generator.failed = true;
				module.erase();
				return false;
			}
			state.context = context;
			for (size_t i = 0; i < items.size(); ++i) {
				CompileTimeItem& item = items[i];
				state.declaration = item.declaration;
				state.checked = item.checked;
				if (item.emit) {
					item.emit(compiled);
				}
				else if (item.type != nullptr) {
					mlir::Value destination = LLVM::LoadOp::create(compiled.builder, compiled.loc, pointer_type(compiled),
						offset_address(compiled, entry->getArgument(0), i * 8));
					store(compiled, emit_as(compiled, item.node, item.type), destination);
				}
				else {
					emit_expression(compiled, item.node, nullptr);
				}
			}
			// The values are read here, not after it returns, since they can point to temporaries in its frame
			LLVM::CallOp::create(compiled.builder, compiled.loc, compiler_function(compiled, COMPILE_TIME_FINISHED_SYMBOL,
				LLVM::LLVMVoidType::get(compiled.context), {}), mlir::ValueRange{});
			LLVM::ReturnOp::create(compiled.builder, compiled.loc, mlir::ValueRange{});
			compiled.state = nullptr;
		}
		while (!compiled.pending.empty()) {
			Declaration* next = compiled.pending.back();
			compiled.pending.pop_back();
			generate_function(compiled, next);
		}
		if (!compiled.unchecked.empty()) {
			*unchecked = compiled.unchecked;
			module.erase();
			return false;
		}
		if (quiet && compiled.failed) {
			module.erase();
			return false;
		}
		for (const Generator::HeldError& error : compiled.held) {
			report_error(ErrorCode::E5002, error.file_path, error.line, error.column, error.what);
		}
		finish_module(compiled);
		if (compiled.failed || mlir::failed(mlir::verify(module))) {
			generator.failed = true;
			module.erase();
			return false;
		}
		CompileTimeData& data = compile_time_data(generator.program);
		CompileTimeRun run;
		run.file_path = compiled.file_path;
		run.line = first->value.line_number;
		run.column = first->value.column_number;
		run.symbols = compiled.compile_time_symbols;
		run.symbols.emplace_back(COMPILER_SERVICE_SYMBOL, reinterpret_cast<const void*>(&compiler_service));
		run.types = &data.described_types();
		auto llvm_context = std::make_unique<llvm::LLVMContext>();
		std::unique_ptr<llvm::Module> lowered = lower_to_llvm(module, *llvm_context, options);
		module.erase();
		if (lowered == nullptr) {
			generator.failed = true;
			return false;
		}
		// Where each item's value goes
		std::vector<std::vector<uint64_t>> buffers;
		std::vector<void*> destinations;
		for (const CompileTimeItem& item : items) {
			buffers.emplace_back(item.type != nullptr ? (item.type->size + 7) / 8 + 1 : 1);
			destinations.push_back(buffers.back().data());
		}
		bool captured = true;
		std::string error;
		/*
		 * The program's options, not the ones compile-time code is compiled with, when this runs from compile-time code:
		 * a constant that code names, worked out as the code is generated, as an #if's condition is
		 */
		const Options* program_options = !generator.compile_time ? generator.options
			: generator.program_options != nullptr ? generator.program_options
			: service_scope != nullptr ? service_scope->options : generator.options;
		ServiceScope scope{ generator.program, program_options };
		scope.build_started = in_input_package(compiled.file_path, *program_options);
		scope.unsatisfied = unsatisfied;
		ServiceScope* outer_scope = service_scope;
		service_scope = &scope;
		const RunResult ran = run_on_host(std::move(lowered), std::move(llvm_context), std::string(COMPILE_TIME_ENTRY),
			destinations.data(), [&]() {
				for (size_t i = 0; i < items.size(); ++i) {
					CompileTimeItem& item = items[i];
					if (item.type != nullptr && item.result != nullptr) {
						const uint8_t* bytes = reinterpret_cast<const uint8_t*>(buffers[i].data());
						item.result->bytes.assign(bytes, bytes + item.type->size);
						const bool failed_before = generator.failed;
						const size_t held_before = generator.held.size();
						// An #insert's Code: the tree it holds, which belongs to the program and outlives the run
						TypeInfo const* base_type = get_base_type(item.type);
						if (item.result->wants_code && base_type != nullptr && TypeInfoVariant::STRUCT == base_type->variant
							&& is_code_struct(generator, static_cast<TypeInfoStruct const*>(base_type))) {
							uint64_t handle = 0;
							std::memcpy(&handle, bytes, sizeof(handle));
							item.result->code = handle == 0 || handle > scope.codes.size() ? nullptr : scope.codes[handle - 1];
							item.result->code_reported = scope.code_reported;
							continue;
						}
						const bool kept = capture_pointed(generator, item.type, item.result->bytes.data(), 0, *item.result, item.node);
						if (item.captured != nullptr) {
							// Left out on its own, without failing the others
							*item.captured = kept;
							generator.failed = failed_before;
							generator.held.resize(held_before);
						}
						else {
							captured = kept && captured;
						}
					}
				}
			}, run, error, compiled.links);
		service_scope = outer_scope;
		// Reflection described functions before they were resolved: the run doesn't count, and is done again once they are
		if (!scope.unresolved.empty() && unchecked != nullptr) {
			*unchecked = scope.unresolved;
			return false;
		}
		report_held(scope);
		if (RunResult::NOT_COMPILED == ran) {
			unsupported(generator, first, std::format("compile-time code couldn't run: {}", error));
			return false;
		}
		if (RunResult::FAILED == ran) {
			generator.failed = true;
			return false;
		}
		return captured;
	}

	static bool run_at_compile_time(Generator& generator, ast::Node* node, TypeInfo* type, CheckedBody* checked,
		Declaration* declaration, CompileTimeValue& result, std::vector<Declaration*>* unchecked = nullptr) {

		std::vector<CompileTimeItem> items{ CompileTimeItem{ node, type, checked, declaration, &result } };
		return run_items(generator, items, unchecked);
	}

	/*
	 * A constant whose value calls a function: run once, the first time it's used, and the same constant
	 * after that.
	 */
	// What checking already ran for key, a constant's declaration or a #run's node, if it did.
	static std::optional<CompileTimeValue> already_run(Generator& generator, const void* key) {
		std::scoped_lock<std::mutex> lock(generator.names.mutex);
		auto iter = generator.names.evaluations.find(key);
		if (iter == generator.names.evaluations.end() || Evaluation::State::DONE != iter->second->state) {
			return std::nullopt;
		}
		return iter->second->value;
	}

	/*
	 * A constant whose value calls a function, worked out by running it the first time it's asked for, kept in
	 * compile_time_values: what checking ran already, or what it runs now. Null if it couldn't be run, or waits for
	 * what checking hasn't got to yet, which is added to unchecked. Generating a program and reaching it under
	 * --check (reach_program) both run it this way, so a check reports what generating would.
	 */
	static const CompileTimeValue* executed_value(Generator& generator, Declaration* declaration) {
		auto iter = generator.compile_time_values.find(declaration);
		if (iter == generator.compile_time_values.end()) {
			if (std::optional<CompileTimeValue> ran = already_run(generator, declaration)) {
				iter = generator.compile_time_values.emplace(declaration, std::move(*ran)).first;
			}
		}
		if (iter == generator.compile_time_values.end()) {
			// A constant that's a #run: what it runs, rather than code that runs it only to copy out what it gives
			ast::Node* definition = definition_value(declaration->node);
			const bool directive = definition != nullptr && ast::NodeType::DIRECTIVE == definition->node_type
				&& is_text(definition->value.value, "#run") && !definition->children.empty();
			std::optional<CompileTimeValue> ran = directive ? already_run(generator, definition) : std::nullopt;
			CompileTimeValue result;
			if (ran.has_value()) {
				result = std::move(*ran);
			}
			else {
				/*
				 * Compile-time code still collecting what it reaches waits for what this constant's value reaches
				 * too, as for its own calls: a function checking hasn't got to yet is waited for, not an error
				 */
				std::vector<Declaration*> waiting;
				const bool ran_now = run_at_compile_time(generator, directive ? definition->children[0] : definition,
					declaration->value_type, declaration->checked.get(), declaration, result, generator.collecting ? &waiting : nullptr);
				if (!waiting.empty()) {
					generator.unchecked.insert(generator.unchecked.end(), waiting.begin(), waiting.end());
					return nullptr;
				}
				if (!ran_now) {
					return nullptr;
				}
			}
			iter = generator.compile_time_values.emplace(declaration, std::move(result)).first;
		}
		return &iter->second;
	}

	/*
	 * A #run in an expression of the function generator.state is in, giving result_type: run once, the first time
	 * it's reached, and kept in compile_time_values by its node, as executed_value keeps a constant's. Null if it
	 * couldn't be run, or waits for what checking hasn't got to yet: inside compile-time code still collecting what
	 * it reaches, a function another thread hasn't finished checking is waited for, and the outer code run again.
	 */
	static const CompileTimeValue* executed_run(Generator& generator, ast::Node* node, TypeInfo* result_type) {
		auto iter = generator.compile_time_values.find(node);
		if (iter == generator.compile_time_values.end()) {
			if (std::optional<CompileTimeValue> checked = already_run(generator, node)) {
				iter = generator.compile_time_values.emplace(node, std::move(*checked)).first;
			}
		}
		if (iter == generator.compile_time_values.end()) {
			CompileTimeValue ran;
			std::vector<Declaration*> waiting;
			const bool ran_now = run_at_compile_time(generator, node->children[0], result_type, generator.state->checked,
				generator.state->declaration, ran, generator.collecting ? &waiting : nullptr);
			if (!waiting.empty()) {
				generator.unchecked.insert(generator.unchecked.end(), waiting.begin(), waiting.end());
				return nullptr;
			}
			if (!ran_now) {
				return nullptr;
			}
			iter = generator.compile_time_values.emplace(node, std::move(ran)).first;
		}
		return &iter->second;
	}

	/*
	 * A #run statement of the function generator.state is in, run once, when it's first reached, for what it does;
	 * kept in compile_time_values by its node.
	 */
	static void executed_run_statement(Generator& generator, ast::Node* statement) {
		if (generator.compile_time_values.contains(statement)) {
			return;
		}
		// Waiting, inside compile-time code still collecting, for what it reaches, as a #run expression does
		CompileTimeValue ran;
		std::vector<Declaration*> waiting;
		run_at_compile_time(generator, statement->children[0], nullptr, generator.state->checked,
			generator.state->declaration, ran, generator.collecting ? &waiting : nullptr);
		if (!waiting.empty()) {
			generator.unchecked.insert(generator.unchecked.end(), waiting.begin(), waiting.end());
			return;
		}
		generator.compile_time_values.emplace(statement, std::move(ran));
	}

	static mlir::Value executed_constant(Generator& generator, Declaration* declaration, TypeInfo* type, const ast::Node* where) {
		(void)where;
		const CompileTimeValue* value = executed_value(generator, declaration);
		if (value == nullptr) {
			return zero_of(generator, llvm_type(generator, type));
		}
		return convert(generator, constant_from(generator, declaration->value_type, *value, 0), declaration->value_type, type);
	}

	static mlir::Value emit_constant_value(Generator& generator, Declaration* declaration, TypeInfo* type, const ast::Node* where) {
		if (generator.inlining.contains(declaration)) {
			unsupported(generator, where, std::format("{} refers to itself", text_of(declaration->name)));
			return zero_of(generator, llvm_type(generator, type));
		}
		if (generator.collecting && declaration->checked == nullptr) {
			generator.unchecked.push_back(declaration);
			return zero_of(generator, llvm_type(generator, type));
		}
		if (needs_execution(declaration)) {
			return executed_constant(generator, declaration, type, where);
		}
		FunctionState constant_state;
		constant_state.declaration = declaration;
		constant_state.checked = declaration->checked.get();
		constant_state.context = generator.state != nullptr ? generator.state->context : mlir::Value();
		constant_state.entry = generator.state != nullptr ? generator.state->entry : nullptr;
		constant_state.field_default = generator.state != nullptr ? generator.state->field_default : nullptr;
		FunctionState* outer = generator.state;
		generator.state = &constant_state;
		generator.inlining.insert(declaration);
		mlir::Value result = emit_as(generator, definition_value(declaration->node), type);
		generator.inlining.erase(declaration);
		generator.state = outer;
		return result;
	}

	static LLVM::GlobalOp global_for(Generator& generator, Declaration* declaration);

	static int64_t enum_value(TypeInfo const* type, InternedString member) {
		auto enumeration = static_cast<TypeInfoEnum const*>(base(type));
		for (size_t i = 0; i < enumeration->members.size(); ++i) {
			if (*enumeration->members[i] == *member) {
				return static_cast<int64_t>(enumeration->values[i]);
			}
		}
		return 0;
	}

	static bool is_intrinsic(Declaration* called);

	// What a name is: a local, the context, a function, a constant, or something that isn't a value.
	static Emitted emit_name(Generator& generator, ast::Node* node, const CheckedNode* found, TypeInfo* expected) {
		if (found == nullptr || ValueKind::POISONED == found->kind) {
			unsupported(generator, node, std::format("{} wasn't checked", text_of(node->value.value)));
			return value(zero_of(generator, usize_type(generator)), BUILTIN_int);
		}
		Emitted result;
		result.kind = found->kind;
		result.type = found->type;
		result.variant = found->variant;
		result.name = node->value.value;
		if (ValueKind::TYPE == found->kind || ValueKind::PACKAGE == found->kind || ValueKind::BUILTIN_FUNCTION == found->kind
			|| ValueKind::GENERIC_FUNCTION == found->kind) {
			return result;
		}
		FunctionState& state = *generator.state;
		if (found->local != nullptr) {
			// A value from an instance's generic list, a constant
			auto generic_constant = state.checked != nullptr ? state.checked->generic_constants.find(found->local)
				: decltype(state.checked->generic_constants)::const_iterator();
			if (state.checked != nullptr && generic_constant != state.checked->generic_constants.end()) {
				const ConstantValue& constant = generic_constant->second;
				if (ConstantValue::Kind::FUNCTION == constant.kind && constant.function != nullptr) {
					return value(function_value(generator, constant.function),
						found->type);
				}
				const int64_t number = ConstantValue::Kind::BOOLEAN == constant.kind ? (constant.boolean ? 1 : 0)
					: ConstantValue::Kind::ENUM_MEMBER == constant.kind ? enum_value(found->type, intern(constant.member))
					: constant.integer;
				// A derived one is untyped, taking the type it's used as
				TypeInfo* constant_type = found->type != nullptr ? found->type : untyped_as(found->kind, expected);
				return value(constant_int(generator, llvm_type(generator, constant_type), number), constant_type);
			}
			auto kept = state.values.find(found->local);
			if (kept != state.values.end()) {
				return value(kept->second, found->type);
			}
			auto slot = state.slots.find(found->local);
			if (slot != state.slots.end()) {
				return location(slot->second, found->type);
			}
			auto constant = state.constants.find(found->local);
			if (constant != state.constants.end()) {
				TypeInfo* type = is_untyped(found->kind) ? untyped_as(found->kind, expected) : found->type;
				return value(emit_as(generator, constant->second, type), type);
			}
			unsupported(generator, node, std::format("{} can't be generated here", text_of(node->value.value)));
			return value(zero_of(generator, llvm_type(generator, found->type)), found->type);
		}
		Declaration* declaration = found->declaration;
		if (declaration == nullptr && ValueKind::VALUE == found->kind && is_text(node->value.value, "context")) {
			return location(state.context, found->type);
		}
		if (declaration == nullptr) {
			// OS and TARGET_ARCH: the target's member of their enum, as #if compares them
			if (ValueKind::VALUE == found->kind && (is_text(node->value.value, "OS") || is_text(node->value.value, "TARGET_ARCH"))) {
				if (auto target = target_member(generator, node->value.value, found->type)) {
					return value(constant_int(generator, llvm_type(generator, found->type), static_cast<int64_t>(*target)), found->type);
				}
			}
			if (ValueKind::VALUE == found->kind) {
				unsupported(generator, node, std::format("{} can't be generated yet", text_of(node->value.value)));
				return value(zero_of(generator, llvm_type(generator, found->type)), found->type);
			}
			return result;
		}
		if (is_untyped(found->kind)) {
			TypeInfo* type = untyped_as(found->kind, expected);
			return value(emit_constant_value(generator, declaration, type, node), type);
		}
		if (DeclarationKind::FUNCTION == declaration->kind && declaration->value_type != nullptr) {
			if (is_intrinsic(declaration)) {
				// Only called, never a value, since it's instructions rather than a function
				return result;
			}
			return value(function_value(generator, declaration), declaration->value_type);
		}
		if (DeclarationKind::VALUE == declaration->kind && declaration->value_type != nullptr && ValueKind::VALUE == found->kind) {
			if (!in_function(generator)) {
				// In another constant's value, which can't read a global: its address, or its value again
				Emitted constant = location(LLVM::AddressOfOp::create(generator.builder, generator.loc,
					global_for(generator, declaration)), declaration->value_type);
				constant.constant = declaration;
				return constant;
			}
			LLVM::GlobalOp global = global_for(generator, declaration);
			return location(LLVM::AddressOfOp::create(generator.builder, generator.loc, global), declaration->value_type);
		}
		return result;
	}

	// A member of a struct by name, at any depth through using: its offset, type and LLVM path.
	static bool find_member(Generator& generator, TypeInfoStruct const* structure, InternedString name, size_t& offset,
		TypeInfo*& type, std::vector<int64_t>& path) {

		llvm_type(generator, structure);
		const std::vector<int64_t> elements = generator.member_elements[structure];
		for (size_t i = 0; i < structure->members.size(); ++i) {
			const StructMember& member = structure->members[i];
			if (member.name != nullptr && !member.is_using && *member.name == *name) {
				offset = member.offset;
				type = member.member_type;
				path.push_back(elements[i]);
				return true;
			}
		}
		for (size_t i = 0; i < structure->members.size(); ++i) {
			const StructMember& member = structure->members[i];
			TypeInfo const* included = base(member.member_type);
			if ((member.is_using || member.name == nullptr) && included != nullptr && TypeInfoVariant::STRUCT == included->variant) {
				std::vector<int64_t> inner_path{ elements[i] };
				size_t inner = 0;
				if (find_member(generator, static_cast<TypeInfoStruct const*>(included), name, inner, type, inner_path)) {
					offset = member.offset + inner;
					path.insert(path.end(), inner_path.begin(), inner_path.end());
					return true;
				}
			}
		}
		for (size_t i = 0; i < structure->members.size(); ++i) {
			const StructMember& member = structure->members[i];
			if (member.is_using && member.name != nullptr && *member.name == *name) {
				offset = member.offset;
				type = member.member_type;
				path.push_back(elements[i]);
				return true;
			}
		}
		return false;
	}

	// ---------------------------------------------------------------------------------------------
	// Type descriptors: the base/compiler TypeInfo each type value points to (docs/types.md, any)

	// A read-only global whose value build emits, and its address.
	static mlir::Value constant_global(Generator& generator, mlir::Type type, size_t alignment, const std::string& name,
		const std::function<mlir::Value()>& build) {

		LLVM::GlobalOp global;
		{
			mlir::OpBuilder::InsertionGuard guard(generator.builder);
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			global = LLVM::GlobalOp::create(generator.builder, generator.loc, type, true, LLVM::Linkage::Private, name,
				mlir::Attribute(), alignment);
			generator.builder.setInsertionPointToStart(generator.builder.createBlock(&global.getInitializerRegion()));
			FunctionState* outer = generator.state;
			generator.state = nullptr;
			mlir::Value initial = build();
			generator.state = outer;
			LLVM::ReturnOp::create(generator.builder, generator.loc, initial);
		}
		return LLVM::AddressOfOp::create(generator.builder, generator.loc, global);
	}

	static std::string name_or_empty(InternedString name) {
		return name != nullptr ? text_of(name) : std::string();
	}

	static mlir::Value type_descriptor(Generator& generator, TypeInfo const* type);

	/*
	 * A value of one of base/compiler's structs, made field by field by name, so it follows their
	 * declarations' layout. Fields that aren't set are zero.
	 */
	struct ConstantStruct {
		Generator& generator;
		TypeInfoStruct const* type;
		mlir::Value whole;

		ConstantStruct(Generator& generator_, TypeInfo const* type_)
			: generator{ generator_ }
			, type{ static_cast<TypeInfoStruct const*>(base(type_)) }
			, whole{ zero_of(generator_, llvm_type(generator_, type_)) }
		{}

		// The field's type, or null if the struct has no such field.
		TypeInfo* field(std::string_view name, std::vector<int64_t>& path) {
			size_t offset = 0;
			TypeInfo* field_type = nullptr;
			if (!find_member(generator, type, intern(std::string(name)), offset, field_type, path)) {
				unsupported(generator, nullptr, std::format("{} has no member {}, which type information needs",
					name_or_empty(type->name), name));
				return nullptr;
			}
			return field_type;
		}

		void set(std::string_view name, const std::function<mlir::Value(TypeInfo*)>& make) {
			std::vector<int64_t> path;
			if (TypeInfo* field_type = field(name, path)) {
				whole = insert(generator, whole, make(field_type), path);
			}
		}

		void number(std::string_view name, uint64_t value) {
			set(name, [&](TypeInfo* field_type) { return constant_number(generator, field_type, value); });
		}

		void flag(std::string_view name, bool value) {
			number(name, value ? 1 : 0);
		}

		void text(std::string_view name, const std::string& value) {
			set(name, [&](TypeInfo*) { return constant_string(generator, value); });
		}

		// A ptr[TypeInfo]: the type's descriptor, or null.
		void type_of(std::string_view name, TypeInfo const* value) {
			set(name, [&](TypeInfo*) {
				return value != nullptr ? type_descriptor(generator, value) : zero_of(generator, pointer_type(generator));
			});
		}

		// An enum member of the field's enum type, by name.
		void member(std::string_view name, std::string_view member_name) {
			set(name, [&](TypeInfo* field_type) {
				auto enum_type = static_cast<TypeInfoEnum const*>(base(field_type));
				uint64_t value = 0;
				for (size_t i = 0; i < enum_type->members.size(); ++i) {
					if (text_of(enum_type->members[i]) == member_name) {
						value = enum_type->values[i];
					}
				}
				return constant_number(generator, field_type, value);
			});
		}

		// A view of count elements, each made by make from the element type and its index.
		void view(std::string_view name, size_t count, const std::function<mlir::Value(TypeInfo*, size_t)>& make) {
			set(name, [&](TypeInfo* field_type) {
				TypeInfo* element = static_cast<TypeInfoArray const*>(base(field_type))->element_type;
				return constant_view(generator, element, count, make);
			});
		}

		static mlir::Value constant_number(Generator& generator, TypeInfo* type, uint64_t value) {
			mlir::Type llvm = llvm_type(generator, type);
			const unsigned width = llvm.getIntOrFloatBitWidth();
			return LLVM::ConstantOp::create(generator.builder, generator.loc, llvm,
				generator.builder.getIntegerAttr(llvm, llvm::APInt(width, value)));
		}

		static mlir::Value constant_string(Generator& generator, const std::string& value) {
			return make_view(generator, constant_int(generator, usize_type(generator), static_cast<int64_t>(value.size())),
				string_bytes(generator, value));
		}

		static mlir::Value constant_view(Generator& generator, TypeInfo* element, size_t count,
			const std::function<mlir::Value(TypeInfo*, size_t)>& make) {

			mlir::Value data = zero_of(generator, pointer_type(generator));
			if (count > 0) {
				mlir::Type array = LLVM::LLVMArrayType::get(llvm_type(generator, element), count);
				data = constant_global(generator, array, std::max<size_t>(element->alignment, 1),
					std::format("type_info.data.{}", generator.type_data++), [&]() {
						mlir::Value elements = zero_of(generator, array);
						for (size_t i = 0; i < count; ++i) {
							elements = insert(generator, elements, make(element, i), { static_cast<int64_t>(i) });
						}
						return elements;
					});
			}
			return make_view(generator, constant_int(generator, usize_type(generator), static_cast<int64_t>(count)), data);
		}
	};

	static const char* variant_name(TypeInfoVariant variant) {
		switch (variant) {
			case TypeInfoVariant::ALIAS: return "ALIAS";
			case TypeInfoVariant::ANY: return "ANY";
			// Archetypes are only checked against, never generated
			case TypeInfoVariant::ARCHETYPE: return "VOID";
			case TypeInfoVariant::ARRAY: return "ARRAY";
			case TypeInfoVariant::BOOLEAN: return "BOOLEAN";
			case TypeInfoVariant::CHAR: return "CHAR";
			case TypeInfoVariant::COMPLEX: return "COMPLEX";
			case TypeInfoVariant::ENUM: return "ENUM";
			case TypeInfoVariant::FLOAT: return "FLOAT";
			case TypeInfoVariant::FUNCTION: return "FUNCTION";
			case TypeInfoVariant::INTEGER: return "INTEGER";
			case TypeInfoVariant::POINTER: return "POINTER";
			case TypeInfoVariant::QUATERNION: return "QUATERNION";
			case TypeInfoVariant::STRING: return "STRING";
			case TypeInfoVariant::STRUCT: return "STRUCT";
			case TypeInfoVariant::TYPE: return "TYPE";
			case TypeInfoVariant::UNION: return "UNION";
			case TypeInfoVariant::VECTOR: return "VECTOR";
			case TypeInfoVariant::VOID: return "VOID";
			case TypeInfoVariant::MATRIX: return "MATRIX";
		}
		return "VOID";
	}

	static const char* endianness_name(Endianness endianness) {
		return Endianness::BIG == endianness ? "BIG" : Endianness::LITTLE == endianness ? "LITTLE" : "SYSTEM";
	}

	static const char* array_type_name(ArrayType array_type) {
		return ArrayType::STATIC == array_type ? "STATIC" : ArrayType::VIEW == array_type ? "VIEW" : "DYNAMIC";
	}

	// The base/compiler struct describing a type of this variant: TypeInfoEnum for an enum, and so on.
	static const char* descriptor_struct(TypeInfoVariant variant) {
		switch (variant) {
			case TypeInfoVariant::ALIAS: return "TypeInfoAlias";
			case TypeInfoVariant::ARRAY: return "TypeInfoArray";
			case TypeInfoVariant::ENUM: return "TypeInfoEnum";
			case TypeInfoVariant::FLOAT: return "TypeInfoFloat";
			case TypeInfoVariant::FUNCTION: return "TypeInfoFunction";
			case TypeInfoVariant::INTEGER: return "TypeInfoInteger";
			case TypeInfoVariant::POINTER: return "TypeInfoPointer";
			case TypeInfoVariant::STRING: return "TypeInfoString";
			case TypeInfoVariant::STRUCT: return "TypeInfoStruct";
			case TypeInfoVariant::UNION: return "TypeInfoUnion";
			case TypeInfoVariant::VECTOR: return "TypeInfoVector";
			case TypeInfoVariant::MATRIX: return "TypeInfoMatrix";
			case TypeInfoVariant::ANY:
			case TypeInfoVariant::ARCHETYPE:
			case TypeInfoVariant::BOOLEAN:
			case TypeInfoVariant::CHAR:
			case TypeInfoVariant::COMPLEX:
			case TypeInfoVariant::QUATERNION:
			case TypeInfoVariant::TYPE:
			case TypeInfoVariant::VOID:
				break;
		}
		return "TypeInfo";
	}

	// The fields particular to a type's variant, after variant and size.
	static void describe(Generator& generator, TypeInfo const* type, ConstantStruct& info) {
		switch (type->variant) {
			case TypeInfoVariant::VECTOR: {
				auto vector = static_cast<TypeInfoVector const*>(type);
				info.type_of("element_type", vector->element_type);
				info.number("count", vector->count);
				info.flag("is_bits", vector->is_bits);
				break;
			}
			case TypeInfoVariant::MATRIX: {
				auto matrix = static_cast<TypeInfoMatrix const*>(type);
				info.type_of("element_type", matrix->element_type);
				info.number("rows", matrix->rows);
				info.number("columns", matrix->columns);
				break;
			}
			case TypeInfoVariant::ALIAS: {
				auto alias = static_cast<TypeInfoAlias const*>(type);
				info.type_of("base_type", alias->base_type);
				info.text("name", name_or_empty(alias->name));
				info.flag("is_distinct", alias->distinct);
				break;
			}
			case TypeInfoVariant::ARRAY: {
				// Each dimension, outermost first, down to the first element type that isn't an array
				std::vector<TypeInfoArray const*> dimensions;
				TypeInfo const* element = type;
				while (element != nullptr && TypeInfoVariant::ARRAY == element->variant) {
					dimensions.push_back(static_cast<TypeInfoArray const*>(element));
					element = base(static_cast<TypeInfoArray const*>(element)->element_type);
				}
				info.type_of("base_type", dimensions.back()->element_type);
				info.view("dimensions", dimensions.size(), [&](TypeInfo* element_type, size_t i) {
					ConstantStruct dimension(generator, element_type);
					dimension.member("type", array_type_name(dimensions[i]->array_type));
					dimension.number("count", dimensions[i]->count);
					dimension.number("is_mutable", dimensions[i]->is_mutable);
					return dimension.whole;
				});
				break;
			}
			case TypeInfoVariant::ENUM: {
				auto enum_type = static_cast<TypeInfoEnum const*>(type);
				info.text("name", name_or_empty(enum_type->name));
				info.type_of("backing_type", enum_type->backing_type != nullptr ? enum_type->backing_type : BUILTIN_uint);
				info.view("members", enum_type->members.size(), [&](TypeInfo*, size_t i) {
					return ConstantStruct::constant_string(generator, text_of(enum_type->members[i]));
				});
				info.view("values", enum_type->values.size(), [&](TypeInfo* element_type, size_t i) {
					return ConstantStruct::constant_number(generator, element_type, enum_type->values[i]);
				});
				break;
			}
			case TypeInfoVariant::FLOAT:
				info.member("endianness", endianness_name(static_cast<TypeInfoFloat const*>(type)->endianness));
				break;
			case TypeInfoVariant::FUNCTION: {
				auto function = static_cast<TypeInfoFunction const*>(type);
				info.view("input", function->input.size(), [&](TypeInfo* element_type, size_t i) {
					const FunctionInput& input = function->input[i];
					ConstantStruct parameter(generator, element_type);
					parameter.type_of("type", input.type);
					parameter.text("name", name_or_empty(input.name));
					parameter.flag("is_varargs", input.is_varargs);
					parameter.flag("is_escaping", input.is_escaping);
					return parameter.whole;
				});
				info.view("output", function->output.size(), [&](TypeInfo* element_type, size_t i) {
					ConstantStruct output(generator, element_type);
					output.type_of("type", function->output[i].type);
					return output.whole;
				});
				info.flag("never_returns", function->never_returns);
				break;
			}
			case TypeInfoVariant::INTEGER: {
				auto integer = static_cast<TypeInfoInteger const*>(type);
				info.flag("is_signed", integer->is_signed);
				info.member("endianness", endianness_name(integer->endianness));
				break;
			}
			case TypeInfoVariant::POINTER: {
				auto pointer = static_cast<TypeInfoPointer const*>(type);
				info.type_of("base_type", pointer->base_type);
				info.flag("is_relative", pointer->is_relative);
				info.flag("is_mutable", pointer->is_mutable);
				break;
			}
			case TypeInfoVariant::STRING:
				info.flag("is_raw", static_cast<TypeInfoString const*>(type)->is_raw);
				break;
			case TypeInfoVariant::STRUCT: {
				auto structure = static_cast<TypeInfoStruct const*>(type);
				info.text("name", name_or_empty(structure->name));
				//TODO(claude) members' default values, which need constants of any type
				info.view("members", structure->members.size(), [&](TypeInfo* element_type, size_t i) {
					const StructMember& member = structure->members[i];
					ConstantStruct described(generator, element_type);
					described.text("name", name_or_empty(member.name));
					described.type_of("member_type", member.member_type);
					described.number("offset", member.offset);
					described.flag("has_value", member.has_value);
					described.flag("is_using", member.is_using);
					described.flag("has_at_most", member.has_at_most);
					described.number("at_most", member.at_most);
					return described.whole;
				});
				info.number("alignment", type->alignment);
				info.flag("is_scoped", structure->is_scoped);
				info.flag("is_unrestricted", structure->is_unrestricted);
				info.flag("is_packed", structure->is_packed);
				info.flag("is_union", structure->is_union);
				info.flag("is_secret", is_secret_type(type));
				break;
			}
			case TypeInfoVariant::UNION: {
				auto union_type = static_cast<TypeInfoUnion const*>(type);
				info.text("name", name_or_empty(union_type->name));
				info.view("variants", union_type->variants.size(), [&](TypeInfo* element_type, size_t i) {
					const UnionVariant& variant = union_type->variants[i];
					ConstantStruct described(generator, element_type);
					described.text("name", name_or_empty(variant.name));
					described.view("types", variant.types.size(), [&](TypeInfo*, size_t j) {
						return type_descriptor(generator, variant.types[j]);
					});
					described.view("offsets", variant.offsets.size(), [&](TypeInfo* offset_type, size_t j) {
						return ConstantStruct::constant_number(generator, offset_type, variant.offsets[j]);
					});
					return described.whole;
				});
				info.type_of("tag_type", union_type->null_is_none ? nullptr : union_type->tag_type);
				info.flag("null_is_none", union_type->null_is_none);
				break;
			}
			// Only a variant and a size
			case TypeInfoVariant::ANY:
			case TypeInfoVariant::ARCHETYPE:
			case TypeInfoVariant::BOOLEAN:
			case TypeInfoVariant::CHAR:
			case TypeInfoVariant::COMPLEX:
			case TypeInfoVariant::QUATERNION:
			case TypeInfoVariant::TYPE:
			case TypeInfoVariant::VOID:
				break;
		}
	}

	/*
	 * The types a descriptor holds by value that aren't laid out yet, which compile-time code waits for, like a
	 * function type's Result instance whose variants another thread is still working out: their declarations, in
	 * unchecked. What's behind a pointer, a view or a dynamic array isn't waited for, since it may be the very
	 * type whose #insert is asking, like Node's own in Node :: struct { #insert fields_from(Edge) } with
	 * Edge :: struct { from : ptr[Node] }; its descriptor is made again once it's laid out (reflection.cpp).
	 */
	static void wait_for_described(Generator& generator, TypeInfo const* type, std::set<TypeInfo const*>& seen) {
		type = get_base_type_or_alias(type);
		if (type == nullptr || !seen.insert(type).second) {
			return;
		}
		// One not laid out yet is waited for, not looked into, since another thread may still be filling it in
		if (!type->complete) {
			NameRegistry& names = generator.program->names;
			std::scoped_lock<std::mutex> lock(names.mutex);
			auto found = names.type_declarations.find(const_cast<TypeInfo*>(type));
			if (found != names.type_declarations.end() && !found->second->resolved && !found->second->failed) {
				generator.unchecked.push_back(found->second);
			}
			return;
		}
		switch (type->variant) {
			case TypeInfoVariant::STRUCT:
				for (const StructMember& member : static_cast<const TypeInfoStruct*>(type)->members) {
					wait_for_described(generator, member.member_type, seen);
				}
				break;
			case TypeInfoVariant::UNION:
				for (const UnionVariant& variant : static_cast<const TypeInfoUnion*>(type)->variants) {
					for (TypeInfo const* payload : variant.types) {
						wait_for_described(generator, payload, seen);
					}
				}
				break;
			case TypeInfoVariant::ARRAY: {
				auto array = static_cast<const TypeInfoArray*>(type);
				if (ArrayType::STATIC == array->array_type) {
					wait_for_described(generator, array->element_type, seen);
				}
				break;
			}
			case TypeInfoVariant::ALIAS:
				wait_for_described(generator, static_cast<const TypeInfoAlias*>(type)->base_type, seen);
				break;
			case TypeInfoVariant::VECTOR:
				wait_for_described(generator, static_cast<const TypeInfoVector*>(type)->element_type, seen);
				break;
			case TypeInfoVariant::MATRIX:
				wait_for_described(generator, static_cast<const TypeInfoMatrix*>(type)->element_type, seen);
				break;
			case TypeInfoVariant::FUNCTION: {
				auto function = static_cast<const TypeInfoFunction*>(type);
				for (const FunctionInput& input : function->input) {
					wait_for_described(generator, input.type, seen);
				}
				for (const FunctionOutput& output : function->output) {
					wait_for_described(generator, output.type, seen);
				}
				break;
			}
			// What a pointer points to isn't held, and the rest hold no other types
			case TypeInfoVariant::POINTER:
			case TypeInfoVariant::ENUM:
			case TypeInfoVariant::ANY:
			case TypeInfoVariant::ARCHETYPE:
			case TypeInfoVariant::BOOLEAN:
			case TypeInfoVariant::CHAR:
			case TypeInfoVariant::COMPLEX:
			case TypeInfoVariant::FLOAT:
			case TypeInfoVariant::INTEGER:
			case TypeInfoVariant::QUATERNION:
			case TypeInfoVariant::STRING:
			case TypeInfoVariant::TYPE:
			case TypeInfoVariant::VOID:
				break;
		}
	}

	/*
	 * The address of a type's descriptor, made the first time it's asked for: a read-only TypeInfo,
	 * or the struct for its variant that includes one, like a TypeInfoEnum. A type value is this
	 * address, so two type values are equal when they're the same type. A plain alias is the type
	 * it names; a distinct one has its own descriptor, and so does a generic argument given with mut,
	 * so a constraint can tell, like compiler.Mutable.
	 */
	static mlir::Value type_descriptor(Generator& generator, TypeInfo const* type) {
		if (type == nullptr || !(TypeInfoVariant::ALIAS == type->variant && static_cast<const TypeInfoAlias*>(type)->mutable_argument)) {
			type = get_base_type_or_alias(type);
		}
		auto iter = generator.descriptors.find(type);
		if (iter != generator.descriptors.end()) {
			return LLVM::AddressOfOp::create(generator.builder, generator.loc, iter->second);
		}
		// Compile-time code uses the compiler's descriptors, so a type from reflection equals the same type here
		if (generator.compile_time) {
			if (generator.collecting) {
				std::set<TypeInfo const*> seen;
				wait_for_described(generator, type, seen);
			}
			const uint8_t* described = compile_time_data(generator.program).descriptor(type);
			if (described == nullptr) {
				unsupported(generator, nullptr, std::format("base/compiler isn't laid out yet, for {}'s type information", to_string(type)));
				return zero_of(generator, pointer_type(generator));
			}
			const std::string symbol = std::format("hemera.type.{}", generator.descriptors.size());
			LLVM::GlobalOp global;
			{
				mlir::OpBuilder::InsertionGuard guard(generator.builder);
				generator.builder.setInsertionPointToEnd(generator.module.getBody());
				global = LLVM::GlobalOp::create(generator.builder, generator.loc, integer_type(generator, 1), true,
					LLVM::Linkage::External, symbol, mlir::Attribute(), 8);
			}
			generator.descriptors[type] = global;
			generator.compile_time_symbols.emplace_back(symbol, described);
			return LLVM::AddressOfOp::create(generator.builder, generator.loc, global);
		}
		Declaration* declaration = base_declaration_named(generator, "compiler", descriptor_struct(type->variant));
		TypeInfo* descriptor_type = declaration != nullptr ? declaration->type_value : nullptr;
		if (descriptor_type == nullptr || !descriptor_type->complete || TypeInfoVariant::STRUCT != descriptor_type->variant) {
			unsupported(generator, nullptr, std::format("compiler.{} isn't available for type information",
				descriptor_struct(type->variant)));
			return zero_of(generator, pointer_type(generator));
		}
		mlir::Type llvm = llvm_type(generator, descriptor_type);
		LLVM::GlobalOp global;
		{
			mlir::OpBuilder::InsertionGuard guard(generator.builder);
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			global = LLVM::GlobalOp::create(generator.builder, generator.loc, llvm, true,
				generator.compile_time ? LLVM::Linkage::External : LLVM::Linkage::Private,
				std::format("type_info.{}", generator.descriptors.size()), mlir::Attribute(),
				std::max<size_t>(descriptor_type->alignment, 1));
			// Before its value, which may refer to it, like a struct with a pointer to its own type
			generator.descriptors[type] = global;
			generator.builder.setInsertionPointToStart(generator.builder.createBlock(&global.getInitializerRegion()));
			FunctionState* outer = generator.state;
			generator.state = nullptr;
			ConstantStruct info(generator, descriptor_type);
			info.member("variant", variant_name(type->variant));
			info.number("size", type->size);
			describe(generator, type, info);
			generator.state = outer;
			LLVM::ReturnOp::create(generator.builder, generator.loc, info.whole);
		}
		return LLVM::AddressOfOp::create(generator.builder, generator.loc, global);
	}

	/*
	 * The using pointer field a member is reached through, when the struct has no member of that name
	 * itself (docs/types.md, Structs): its index in the struct.
	 */
	static bool forwarding_member(Generator& generator, TypeInfoStruct const* structure, InternedString name, size_t& index) {
		for (size_t i = 0; i < structure->members.size(); ++i) {
			const StructMember& member = structure->members[i];
			TypeInfo const* used = base(member.member_type);
			if (!member.is_using || member.name == nullptr || used == nullptr || TypeInfoVariant::POINTER != used->variant) {
				continue;
			}
			TypeInfo const* pointed = base(static_cast<TypeInfoPointer const*>(used)->base_type);
			if (pointed == nullptr || TypeInfoVariant::STRUCT != pointed->variant) {
				continue;
			}
			auto target = static_cast<TypeInfoStruct const*>(pointed);
			size_t offset = 0;
			TypeInfo* found_type = nullptr;
			std::vector<int64_t> path;
			size_t inner = 0;
			if (find_member(generator, target, name, offset, found_type, path) || forwarding_member(generator, target, name, inner)) {
				index = i;
				return true;
			}
		}
		return false;
	}

	static Emitted emit_member_named(Generator& generator, Emitted current, InternedString name, TypeInfo* result_type);

	// .member on a value: a struct's field, through a pointer automatically, or a count or data.
	static Emitted emit_member(Generator& generator, Emitted current, ast::Node* name_node, const CheckedNode* found) {
		return emit_member_named(generator, current, name_node->value.value, found->type);
	}

	static Emitted emit_member_named(Generator& generator, Emitted current, InternedString name, TypeInfo* result_type) {
		TypeInfo const* type = base(current.type);
		if (TypeInfoVariant::POINTER == type->variant) {
			auto pointer = static_cast<TypeInfoPointer const*>(type);
			current = location(value_of(generator, current), pointer->base_type);
			type = base(pointer->base_type);
		}
		if (TypeInfoVariant::STRUCT == type->variant) {
			size_t offset = 0;
			TypeInfo* member_type = result_type;
			std::vector<int64_t> path;
			auto structure = static_cast<TypeInfoStruct const*>(type);
			if (!find_member(generator, structure, name, offset, member_type, path)) {
				// Through a using pointer field: the field, then the member of what it points to
				size_t index = 0;
				if (forwarding_member(generator, structure, name, index)) {
					const StructMember& forwarding = structure->members[index];
					Emitted pointer = emit_member_named(generator, current, forwarding.name, forwarding.member_type);
					return emit_member_named(generator, pointer, name, result_type);
				}
			}
			const bool through_union = std::find(path.begin(), path.end(), -1) != path.end();
			if (!current.address && !through_union) {
				// A value: its part
				return value(LLVM::ExtractValueOp::create(generator.builder, generator.loc, current.value, path), member_type);
			}
			return location(offset_address(generator, address_of(generator, current), offset), member_type);
		}
		const std::string member = text_of(name);
		/*
		 * A quaternion's x, y, z or w, an element of its array of floats, or xyz, the first three as an array, where they
		 * are
		 */
		if (TypeInfoVariant::QUATERNION == type->variant) {
			auto composite = static_cast<TypeInfoComposite const*>(type);
			if (member == "xyz") {
				if (current.address) {
					return location(address_of(generator, current), result_type);
				}
				mlir::Value parts = zero_of(generator, llvm_type(generator, result_type));
				for (int64_t i = 0; i < 3; ++i) {
					parts = insert(generator, parts, extract(generator, current.value, i), { i });
				}
				return value(parts, result_type);
			}
			const int part = quaternion_field(member);
			if (!current.address) {
				return value(extract(generator, current.value, part), composite->part_type);
			}
			return location(offset_address(generator, address_of(generator, current), static_cast<size_t>(part) * composite->part_size),
				composite->part_type);
		}
		if (TypeInfoVariant::ARRAY == type->variant && ArrayType::STATIC == static_cast<TypeInfoArray const*>(type)->array_type) {
			auto array = static_cast<TypeInfoArray const*>(type);
			std::vector<int64_t> indices;
			if (array_swizzle(member, array->count, indices)) {
				return emit_swizzle(generator, current, array, indices, result_type);
			}
			return value(constant_int(generator, usize_type(generator), static_cast<int64_t>(array->count)), BUILTIN_usize);
		}
		mlir::Value whole = value_of(generator, current);
		if (TypeInfoVariant::ANY == type->variant) {
			return value(extract(generator, whole, member == "data" ? 0 : 1), result_type);
		}
		// count, data and capacity are the first, second and third parts
		const int64_t part = member == "data" ? 1 : member == "capacity" ? 2 : 0;
		return value(extract(generator, whole, part), result_type);
	}

	// Where an array's or string's elements are, and how many.
	static void elements_of(Generator& generator, Emitted& current, TypeInfo const*& type, mlir::Value& data, mlir::Value& count) {
		if (TypeInfoVariant::POINTER == type->variant) {
			auto pointer = static_cast<TypeInfoPointer const*>(type);
			current = location(value_of(generator, current), pointer->base_type);
			type = base(pointer->base_type);
		}
		if (TypeInfoVariant::ARRAY == type->variant && ArrayType::STATIC == static_cast<TypeInfoArray const*>(type)->array_type) {
			data = address_of(generator, current);
			count = constant_int(generator, usize_type(generator), static_cast<int64_t>(static_cast<TypeInfoArray const*>(type)->count));
			return;
		}
		// A vector's lanes are laid out like an array's elements
		if (TypeInfoVariant::VECTOR == type->variant) {
			data = address_of(generator, current);
			count = constant_int(generator, usize_type(generator), static_cast<int64_t>(static_cast<TypeInfoVector const*>(type)->count));
			return;
		}
		mlir::Value whole = value_of(generator, current);
		if (TypeInfoVariant::STRING == type->variant && static_cast<TypeInfoString const*>(type)->is_raw) {
			data = whole;
			count = constant_int(generator, usize_type(generator), 0);
			return;
		}
		count = extract(generator, whole, 0);
		data = extract(generator, whole, 1);
	}

	static TypeInfo* element_of(TypeInfo const* type) {
		if (TypeInfoVariant::VECTOR == type->variant) {
			return static_cast<TypeInfoVector const*>(type)->element_type;
		}
		return TypeInfoVariant::ARRAY == type->variant ? static_cast<TypeInfoArray const*>(type)->element_type : BUILTIN_char;
	}

	// [index] or [low..<high]: an element, or a view of several.
	// m[row, column]: the element at column × rows + row, where the matrix is (docs/types.md, Matrices).
	static Emitted emit_matrix_element(Generator& generator, Emitted current, const std::vector<ast::Node*>& arguments) {
		TypeInfo const* type = base(current.type);
		if (TypeInfoVariant::POINTER == type->variant) {
			auto pointer = static_cast<TypeInfoPointer const*>(type);
			current = location(value_of(generator, current), pointer->base_type);
			type = base(pointer->base_type);
		}
		auto matrix = static_cast<TypeInfoMatrix const*>(type);
		mlir::Value row = emit_as(generator, arguments[0], BUILTIN_usize);
		mlir::Value column = emit_as(generator, arguments[1], BUILTIN_usize);
		mlir::Value index = LLVM::AddOp::create(generator.builder, generator.loc, LLVM::MulOp::create(generator.builder, generator.loc,
			column, constant_int(generator, usize_type(generator), static_cast<int64_t>(matrix->rows))), row);
		return location(element_address(generator, address_of(generator, current), matrix->element_type, index), matrix->element_type);
	}

	static Emitted emit_index(Generator& generator, Emitted current, ast::Node* index, const CheckedNode* found) {
		TypeInfo const* type = base(current.type);
		mlir::Value data;
		mlir::Value count;
		elements_of(generator, current, type, data, count);
		TypeInfo* element = element_of(type);
		const TokenType op = index->value.type;
		const bool range = ast::NodeType::BINARY_OPERATOR == index->node_type
			&& (TokenType::OPERATOR_RANGE_EXCLUSIVE == op || TokenType::OPERATOR_RANGE_INCLUSIVE == op);
		if (range || ast::NodeType::RANGE_ARRAY == index->node_type) {
			mlir::Value low = constant_int(generator, usize_type(generator), 0);
			mlir::Value high = count;
			if (range && index->children.size() == 2) {
				if (ast::NodeType::RANGE_ARRAY != index->children[0]->node_type) {
					low = emit_as(generator, index->children[0], BUILTIN_usize);
				}
				if (ast::NodeType::RANGE_ARRAY != index->children[1]->node_type) {
					high = emit_as(generator, index->children[1], BUILTIN_usize);
					if (TokenType::OPERATOR_RANGE_INCLUSIVE == op) {
						high = LLVM::AddOp::create(generator.builder, generator.loc, high,
							constant_int(generator, usize_type(generator), 1));
					}
				}
			}
			mlir::Value start = element_address(generator, data, element, low);
			return value(make_view(generator, LLVM::SubOp::create(generator.builder, generator.loc, high, low), start), found->type);
		}
		mlir::Value position = emit_as(generator, index, BUILTIN_usize);
		return location(element_address(generator, data, element, position), element);
	}

	// ---------------------------------------------------------------------------------------------
	// Calls

	static bool is_postfix_marker(const ast::Node* node) {
		return ast::NodeType::DOT_ACCESS == node->node_type
			|| ast::NodeType::PAREN_GROUP == node->node_type
			|| ast::NodeType::ARRAY_DIMENSION == node->node_type
			|| (ast::NodeType::UNARY_OPERATOR == node->node_type
				&& TokenType::OPERATOR_DEREFERENCE == node->value.type);
	}

	static bool is_placeholder(const ast::Node* node) {
		return ast::NodeType::UNDERSCORE == node->node_type
			|| ast::NodeType::PIPE_REORDER_IDENTIFIER == node->node_type;
	}

	// Each parameter's name and default value, in order, from a function's FUNCTION node.
	struct ParameterNode {
		InternedString name = nullptr;
		ast::Node* default_value = nullptr;
	};

	static std::vector<ParameterNode> parameter_nodes(Declaration* function) {
		std::vector<ParameterNode> result;
		if (function == nullptr) {
			return result;
		}
		ast::Node* node = nullptr;
		for (ast::Node* child : function->node->children) {
			if (ast::NodeType::FUNCTION == child->node_type) {
				node = child;
			}
		}
		if (node == nullptr) {
			return result;
		}
		for (ast::Node* list : node->children) {
			if (ast::NodeType::LIST != list->node_type) {
				continue;
			}
			for (ast::Node* parameter : list->children) {
				const bool has_default = ast::NodeType::BINARY_OPERATOR == parameter->node_type && is_assign(parameter)
					&& parameter->children.size() == 2;
				ast::Node* names_node = has_default ? parameter->children[0] : parameter;
				ast::Node* default_value = has_default ? parameter->children[1] : nullptr;
				if (ast::NodeType::COLON != names_node->node_type) {
					result.push_back({ nullptr, default_value });
					continue;
				}
				for (ast::Node* part : names_node->children) {
					if (ast::NodeType::IDENTIFIER == part->node_type) {
						result.push_back({ part->value.value, default_value });
						break;
					}
					if (ast::NodeType::LIST == part->node_type) {
						for (ast::Node* name : part->children) {
							result.push_back({ name->value.value, default_value });
						}
						break;
					}
				}
			}
			break;
		}
		return result;
	}

	// A runtime.SourceCodeLocation of type, as a value: file is a path as current_file gives it.
	static mlir::Value location_value(Generator& generator, TypeInfo* type, const std::string& file, const std::string& function,
		uint32_t line, uint32_t column) {

		mlir::Value result = zero_of(generator, llvm_type(generator, type));
		auto structure = static_cast<TypeInfoStruct const*>(base(type));
		for (const StructMember& member : structure->members) {
			size_t offset = 0;
			TypeInfo* member_type = nullptr;
			std::vector<int64_t> path;
			find_member(generator, structure, member.name, offset, member_type, path);
			const std::string name = text_of(member.name);
			mlir::Value part;
			if (name == "file_path") {
				part = string_value(generator, source_name(generator, file), member.member_type);
			}
			else if (name == "function") {
				part = string_value(generator, function, member.member_type);
			}
			else if (name == "line" || name == "column") {
				part = constant_int(generator, llvm_type(generator, member.member_type), static_cast<int64_t>(name == "line" ? line : column));
			}
			if (part) {
				result = LLVM::InsertValueOp::create(generator.builder, generator.loc, result, part, path);
			}
		}
		return result;
	}

	// The name of the function code is being generated in, for a location: empty outside one.
	static std::string location_function(Generator& generator) {
		return generator.state != nullptr && generator.state->declaration != nullptr ? text_of(generator.state->declaration->name)
			: std::string();
	}

	// #caller_location: where the call is (runtime.SourceCodeLocation).
	static mlir::Value caller_location(Generator& generator, TypeInfo* type, const ast::Node* call) {
		return location_value(generator, type, current_file(generator), location_function(generator),
			static_cast<uint32_t>(call->value.line_number), static_cast<uint32_t>(call->value.column_number));
	}

	/*
	 * #caller_location or #source_location where a parameter too large for registers takes it (parameter_by_pointer):
	 * the address of a read-only global holding it, one for each place, rather than a copy built in the caller's frame,
	 * which a parameter can't be changed through. Passing it is then one instruction, so a small function that passes
	 * its caller's location on a path that ends the program, like an assert, costs LLVM's inliner little more than the
	 * call (docs/calling_convention.md, Large Values).
	 */
	static mlir::Value location_address(Generator& generator, TypeInfo* type, const ast::Node* call) {
		const std::string file = current_file(generator);
		const std::string function = location_function(generator);
		const uint32_t line = static_cast<uint32_t>(call->value.line_number);
		const uint32_t column = static_cast<uint32_t>(call->value.column_number);
		auto key = std::make_tuple(file, function, line, column);
		auto found = generator.locations.find(key);
		LLVM::GlobalOp global;
		if (found != generator.locations.end()) {
			global = found->second;
		}
		else {
			mlir::OpBuilder::InsertionGuard guard(generator.builder);
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			global = LLVM::GlobalOp::create(generator.builder, generator.loc, llvm_type(generator, type), true, LLVM::Linkage::Private,
				std::format("location.{}", generator.locations.size()), mlir::Attribute(), std::max<size_t>(type->alignment, 1));
			generator.builder.setInsertionPointToStart(generator.builder.createBlock(&global.getInitializerRegion()));
			FunctionState* outer = generator.state;
			generator.state = nullptr;
			mlir::Value initial = location_value(generator, type, file, function, line, column);
			generator.state = outer;
			LLVM::ReturnOp::create(generator.builder, generator.loc, initial);
			generator.locations.emplace(std::move(key), global);
		}
		return LLVM::AddressOfOp::create(generator.builder, generator.loc, global);
	}

	// Whether node is #caller_location or #source_location, which location_address can pass.
	static bool is_location_directive(const ast::Node* node) {
		return node != nullptr && ast::NodeType::DIRECTIVE == node->node_type
			&& (is_text(node->value.value, "#caller_location") || is_text(node->value.value, "#source_location"));
	}

	/*
	 * A check generated code makes that failed, like a relative pointer set too far away: context.assertion_handler,
	 * with where and what, which ends the program; or without a context, a trap. Never returns.
	 */
	static void fail_check(Generator& generator, const ast::Node* where, const std::string& message) {
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		Declaration* handler_type = base_declaration_named(generator, "runtime", "AssertionHandler");
		size_t offset = 0;
		TypeInfoFunction const* function = handler_type != nullptr && handler_type->type_value != nullptr
			&& is_variant(handler_type->type_value, TypeInfoVariant::FUNCTION)
			? static_cast<TypeInfoFunction const*>(base(handler_type->type_value)) : nullptr;
		if (generator.state == nullptr || !generator.state->context || function == nullptr || function->input.size() != 2
			|| where == nullptr || !runtime_offset(generator, "Context", "assertion_handler", offset)) {
			LLVM::Trap::create(b, l);
			LLVM::UnreachableOp::create(b, l);
			return;
		}
		mlir::Value handler = LLVM::LoadOp::create(b, l, pointer_type(generator), offset_address(generator, generator.state->context, offset));
		std::vector<mlir::Value> operands{ handler, generator.state->context };
		const bool location_by_pointer = parameter_by_pointer(function, function->input[0]);
		const mlir::Value parts[] = { location_by_pointer ? location_address(generator, function->input[0].type, where)
			: caller_location(generator, function->input[0].type, where), string_value(generator, message, function->input[1].type) };
		for (size_t i = 0; i < 2; ++i) {
			const FunctionInput& input = function->input[i];
			if (i == 0 && location_by_pointer) {
				operands.push_back(parts[i]);
				continue;
			}
			if (parameter_by_pointer(function, input)) {
				mlir::Value slot = make_slot(generator, input.type);
				store(generator, parts[i], slot);
				operands.push_back(slot);
				continue;
			}
			operands.push_back(parts[i]);
		}
		auto call = LLVM::CallOp::create(b, l, function_type(generator, function, true), operands);
		call.setCConv(convention_of(generator, function));
		LLVM::UnreachableOp::create(b, l);
	}

	/*
	 * A parameter's default (docs/functions.md): only simple ones for now, a literal, a constant,
	 * #caller_location, or the context's fields.
	 */
	static Emitted emit_struct_literal(Generator& generator, ast::Node* node, TypeInfo* type);

	/*
	 * The default comes from the function type the call was checked against: a function's own, with what
	 * it inherits from a type it states, or, for a call through a value, the value's type's (docs/functions.md,
	 * Defaults in Function Types).
	 */
	/*
	 * A compile-time parameter's value in the instance called, like count's in chunk[8]: what a call that leaves it out
	 * bound it to, its default worked out where the function is, with the instance's other generic parameters
	 * (docs/types.md, Compile-Time Parameters). Nothing for any other parameter.
	 */
	static std::optional<mlir::Value> compile_time_argument(Generator& generator, Declaration* callee, const FunctionInput& input,
		TypeInfo* type) {

		if (callee == nullptr || callee->generic == nullptr || input.name == nullptr || callee->generic->node == nullptr) {
			return std::nullopt;
		}
		size_t index = 0;
		for (ast::Node* child : callee->generic->node->children) {
			if (ast::NodeType::FUNCTION != child->node_type) {
				continue;
			}
			for (ast::Node* tag : child->children) {
				if (ast::NodeType::GENERIC_TAG != tag->node_type) {
					continue;
				}
				for (ast::Node* parameter : tag->children) {
					const bool listed_value = ast::NodeType::COLON == parameter->node_type && !parameter->children.empty();
					ast::Node* name = listed_value ? parameter->children[0] : parameter;
					if (name->value.value != nullptr && *name->value.value == *input.name && index < callee->generic_values.size()) {
						const ConstantValue& constant = callee->generic_values[index];
						if (ConstantValue::Kind::FUNCTION == constant.kind && constant.function != nullptr) {
							return function_value(generator, constant.function);
						}
						if (ConstantValue::Kind::INTEGER != constant.kind && ConstantValue::Kind::BOOLEAN != constant.kind
							&& ConstantValue::Kind::ENUM_MEMBER != constant.kind) {
							return std::nullopt;
						}
						const int64_t number = ConstantValue::Kind::BOOLEAN == constant.kind ? (constant.boolean ? 1 : 0)
							: ConstantValue::Kind::ENUM_MEMBER == constant.kind ? enum_value(type, intern(constant.member))
							: constant.integer;
						return constant_int(generator, llvm_type(generator, type), number);
					}
					++index;
				}
			}
		}
		return std::nullopt;
	}

	/*
	 * The default a call that leaves out the parameter at index uses: the type's, or the function's own; null if it has
	 * none.
	 */
	static ast::Node* default_node(Declaration* callee, const FunctionInput& input, size_t index) {
		if (input.default_value != nullptr) {
			return input.default_value;
		}
		const std::vector<ParameterNode> parameters = parameter_nodes(callee);
		return index < parameters.size() ? parameters[index].default_value : nullptr;
	}

	static mlir::Value emit_default(Generator& generator, Declaration* callee, const FunctionInput& input, size_t index, TypeInfo* type,
		ast::Node* call) {
		if (std::optional<mlir::Value> bound = compile_time_argument(generator, callee, input, type)) {
			return *bound;
		}
		ast::Node* node = default_node(callee, input, index);
		InternedString package = input.default_value != nullptr ? input.default_package : nullptr;
		if (package == nullptr && callee != nullptr) {
			package = (callee->generic != nullptr ? callee->generic : callee)->package_path;
		}
		if (node == nullptr) {
			unsupported(generator, call, "a call that leaves out a parameter without a default");
			return zero_of(generator, llvm_type(generator, type));
		}
		const ast::NodeType kind = node->node_type;
		if (ast::NodeType::LITERAL == kind) {
			const bool held = is_variant(type, TypeInfoVariant::UNION) && TokenType::KEYWORD_NULL != node->value.type;
			mlir::Value literal = emit_literal(generator, node, held ? held_type(type) : type);
			return held ? convert(generator, literal, held_type(type), type) : literal;
		}
		if (ast::NodeType::DIRECTIVE == kind && is_text(node->value.value, "#caller_location")) {
			return caller_location(generator, type, call);
		}
		// .member: an enum's member, or a union's variant without values, like .None
		if (ast::NodeType::ENUM_SHORTHAND == kind && node->children.empty()) {
			if (is_variant(type, TypeInfoVariant::ENUM)) {
				return constant_int(generator, llvm_type(generator, type), enum_value(type, node->value.value));
			}
			if (is_variant(type, TypeInfoVariant::UNION)) {
				return make_variant(generator, type, variant_named(type, std::string_view(*node->value.value)), {}, {});
			}
		}
		// Type.{} or .{}: zero, but for the struct's defaults
		if (ast::NodeType::STRUCT_LITERAL == kind && is_variant(type, TypeInfoVariant::STRUCT)) {
			bool empty = true;
			for (ast::Node* child : node->children) {
				empty = empty && !(ast::NodeType::LIST == child->node_type && !child->children.empty());
			}
			if (empty) {
				return value_of(generator, emit_struct_literal(generator, node, type));
			}
		}
		if (ast::NodeType::IDENTIFIER == kind && is_text(node->value.value, "context")) {
			// context.field...: read through the current context
			Declaration* context_declaration = base_declaration_named(generator, "runtime", "Context");
			Emitted current = location(generator.state->context, context_declaration != nullptr ? context_declaration->type_value : nullptr);
			for (size_t i = 0; i + 1 < node->children.size() && current.type != nullptr; i += 2) {
				size_t offset = 0;
				TypeInfo* member_type = nullptr;
				std::vector<int64_t> path;
				if (!is_variant(current.type, TypeInfoVariant::STRUCT)
					|| !find_member(generator, static_cast<TypeInfoStruct const*>(base(current.type)), node->children[i + 1]->value.value,
						offset, member_type, path)) {
					break;
				}
				current = location(offset_address(generator, current.address, offset), member_type);
			}
			return convert_emitted(generator, current, type);
		}
		if (ast::NodeType::IDENTIFIER == kind && node->children.empty()) {
			// A constant from the package the default was written in
			Declaration* constant = nullptr;
			{
				std::scoped_lock<std::mutex> lock(generator.names.mutex);
				auto iter = generator.names.declarations.find(std::make_pair(package, node->value.value));
				if (iter != generator.names.declarations.end()) {
					constant = iter->second;
				}
			}
			if (constant != nullptr && constant->value_type == nullptr && constant->untyped != Untyped::NONE) {
				return emit_constant_value(generator, constant, type, call);
			}
			if (constant != nullptr && constant->value_type != nullptr && DeclarationKind::VALUE == constant->kind) {
				LLVM::GlobalOp global = global_for(generator, constant);
				return convert(generator, load(generator, constant->value_type,
					LLVM::AddressOfOp::create(generator.builder, generator.loc, global)), constant->value_type, type);
			}
		}
		/*
		 * Anything else, as checking found it, here in the caller, with the caller's context: a function
		 * type's on its own (check_type_default), a function's with its body (check_parameter_defaults)
		 */
		if (node != nullptr && !input.default_in_body) {
			std::shared_ptr<CheckedBody> checked;
			{
				std::scoped_lock<std::mutex> lock(generator.names.type_defaults_mutex);
				auto found = generator.names.type_defaults.find(node);
				if (found != generator.names.type_defaults.end()) {
					checked = found->second;
				}
			}
			if (checked != nullptr) {
				FunctionState& state = *generator.state;
				CheckedBody* outer = state.checked;
				state.checked = checked.get();
				mlir::Value result = emit_as(generator, node, type);
				state.checked = outer;
				return result;
			}
		}
		if (callee != nullptr && callee->checked != nullptr && callee->checked->nodes.contains(node)) {
			FunctionState& state = *generator.state;
			CheckedBody* outer = state.checked;
			state.checked = callee->checked.get();
			mlir::Value result = emit_as(generator, node, type);
			state.checked = outer;
			return result;
		}
		unsupported(generator, call, "this call leaves out a parameter whose default can't be generated yet");
		return zero_of(generator, llvm_type(generator, type));
	}

	struct CallArgument {
		ast::Node* node = nullptr;
		bool has_value = false;
		Emitted given;
	};

	static mlir::Value argument_as(Generator& generator, const CallArgument& argument, TypeInfo* type) {
		if (argument.has_value) {
			return convert_emitted(generator, argument.given, type);
		}
		return emit_as(generator, argument.node, type);
	}

	/*
	 * An argument for a parameter too large for registers: a copy in a slot of the caller's, made from where
	 * the argument is if it's in memory, whose address is passed (docs/calling_convention.md, Large Values).
	 */
	static mlir::Value argument_copy(Generator& generator, const Emitted& given, TypeInfo* type) {
		mlir::Value slot = make_slot(generator, type);
		if (ValueKind::VARIANT == given.kind) {
			store(generator, make_variant(generator, given.type, given.variant, {}, {}), slot);
			return slot;
		}
		store_emitted(generator, given, type, slot);
		return slot;
	}

	static mlir::Value argument_copy(Generator& generator, const CallArgument& argument, TypeInfo* type) {
		// #source_location as an argument: the address of a constant holding it (location_address)
		if (!argument.has_value && is_location_directive(argument.node)) {
			return location_address(generator, type, argument.node);
		}
		return argument_copy(generator, argument.has_value ? argument.given : emit_expression(generator, argument.node, type), type);
	}

	static mlir::Value value_copy(Generator& generator, mlir::Value value, TypeInfo* type) {
		mlir::Value slot = make_slot(generator, type);
		store(generator, value, slot);
		return slot;
	}

	// Where a call's results go when they're too large for registers: a slot of the caller's, passed first.
	static mlir::Value results_slot(Generator& generator, TypeInfoFunction const* function) {
		size_t alignment = 1;
		for (const FunctionOutput& output : function->output) {
			alignment = std::max(alignment, output.type != nullptr ? output.type->alignment : 1);
		}
		return make_raw_slot(generator, results_type(generator, function), alignment);
	}

	/*
	 * What a call gives, from the call or from its results' slot: one result where it is, rather than loaded
	 * whole, or several as a struct of them.
	 */
	static Emitted call_results(Generator& generator, TypeInfoFunction const* function, LLVM::CallOp call, mlir::Value slot) {
		Emitted result;
		result.never_returns = function->never_returns;
		if (function->output.empty()) {
			return result;
		}
		if (slot && function->output.size() == 1) {
			result = location(slot, function->output[0].type);
			result.never_returns = function->never_returns;
			return result;
		}
		result.kind = ValueKind::VALUE;
		result.value = slot ? static_cast<mlir::Value>(LLVM::LoadOp::create(generator.builder, generator.loc,
			results_type(generator, function), slot)) : call.getResult();
		if (function->output.size() == 1) {
			result.type = function->output[0].type;
		}
		else {
			result.kind = ValueKind::RESULTS;
			for (const FunctionOutput& output : function->output) {
				result.results.push_back(output.type);
			}
		}
		return result;
	}

	static Emitted never_returning() {
		Emitted result;
		result.never_returns = true;
		return result;
	}

	/*
	 * real(x), imag(x), jmag(q), kmag(q): the part; conj(x): the imaginary parts negated; abs(x): the square root of the
	 * sum of the parts' squares, or an integer's or float's absolute value (docs/types.md, Complex Numbers and Quaternions)
	 */
	static Emitted emit_number_builtin(Generator& generator, ast::Node* paren, const std::string& name, ast::Node* argument) {
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		TypeInfo* result_type = type_at(generator, paren, nullptr);
		const CheckedNode* found = checked(generator, argument);
		TypeInfo* type = found != nullptr && is_untyped(found->kind) ? usual(found->kind)
			: native_of(type_at(generator, argument, nullptr));
		mlir::Value operand = emit_as(generator, argument, type);
		if (!is_composite(type)) {
			// abs of an integer or a float
			if (is_float(type)) {
				return value(LLVM::FAbsOp::create(b, l, operand), result_type);
			}
			mlir::Value zero = constant_int(generator, operand.getType(), 0);
			mlir::Value negative = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::slt, operand, zero);
			return value(LLVM::SelectOp::create(b, l, negative, LLVM::SubOp::create(b, l, zero, operand), operand), result_type);
		}
		auto composite = static_cast<TypeInfoComposite const*>(base(type));
		const int real = composite_part(type, "real");
		if (name == "conj") {
			mlir::Value result = operand;
			for (size_t i = 0; i < composite->parts; ++i) {
				if (static_cast<int>(i) != real) {
					result = insert(generator, result, LLVM::FNegOp::create(b, l, extract(generator, operand, static_cast<int64_t>(i))),
						{ static_cast<int64_t>(i) });
				}
			}
			return value(result, result_type);
		}
		if (name == "abs") {
			mlir::Value sum;
			for (size_t i = 0; i < composite->parts; ++i) {
				mlir::Value part = extract(generator, operand, static_cast<int64_t>(i));
				mlir::Value square = LLVM::FMulOp::create(b, l, part, part);
				sum = sum ? static_cast<mlir::Value>(LLVM::FAddOp::create(b, l, sum, square)) : square;
			}
			return value(LLVM::SqrtOp::create(b, l, sum), result_type);
		}
		return value(extract(generator, operand, composite_part(type, name)), result_type);
	}

	// A builtin function's call: size_of, align_of, offset_of, todo.
	static Emitted emit_builtin_call(Generator& generator, ast::Node* paren, const std::vector<ast::Node*>& arguments,
		const Emitted& callee) {

		const std::string name = text_of(callee.name);
		if (name == "todo") {
			LLVM::Trap::create(generator.builder, generator.loc);
			return never_returning();
		}
		if ((name == "type_info_of" || name == "type_of") && arguments.size() == 1) {
			// A type's descriptor, without evaluating a value whose type it is; a type value is its address already
			TypeInfo* result_type = type_at(generator, paren, nullptr);
			const CheckedNode* found = checked(generator, arguments[0]);
			if (found != nullptr && (ValueKind::TYPE == found->kind || name == "type_of")) {
				return value(type_descriptor(generator, found->type), result_type);
			}
			return value(value_of(generator, emit_expression(generator, arguments[0], nullptr)), result_type);
		}
		// Whether a type's values are secrets: known from the type, which is named
		if (name == "is_secret_type" && arguments.size() == 1) {
			const CheckedNode* given = checked(generator, arguments[0]);
			return value(boolean(generator, given != nullptr && ValueKind::TYPE == given->kind && is_secret_type(given->type)), BUILTIN_bool);
		}
		// Whether a type's values start with defaults: known from the type, which is named
		if (name == "has_defaults" && arguments.size() == 1) {
			const CheckedNode* given = checked(generator, arguments[0]);
			return value(boolean(generator, given != nullptr && ValueKind::TYPE == given->kind && has_defaults(given->type)), BUILTIN_bool);
		}
		/*
		 * Whether two types are the same once aliases that aren't distinct are followed: known when both are named,
		 * or else by following each descriptor's base_type while it's such an alias, and comparing where they end
		 */
		if (name == "types_are_aliases" && arguments.size() == 2) {
			const CheckedNode* left = checked(generator, arguments[0]);
			const CheckedNode* right = checked(generator, arguments[1]);
			if (left != nullptr && right != nullptr && ValueKind::TYPE == left->kind && ValueKind::TYPE == right->kind) {
				return value(boolean(generator, same_type(left->type, right->type)), BUILTIN_bool);
			}
			Declaration* alias = base_declaration_named(generator, "compiler", "TypeInfoAlias");
			TypeInfo const* layout = alias != nullptr ? base(alias->type_value) : nullptr;
			if (layout == nullptr || TypeInfoVariant::STRUCT != layout->variant) {
				unsupported(generator, paren, "compiler.TypeInfoAlias isn't available for types_are_aliases");
				return value(boolean(generator, false), BUILTIN_bool);
			}
			auto structure = static_cast<TypeInfoStruct const*>(layout);
			size_t variant_offset = 0, base_offset = 0, distinct_offset = 0;
			TypeInfo* variant_type = nullptr;
			TypeInfo* base_type = nullptr;
			TypeInfo* distinct_type = nullptr;
			std::vector<int64_t> path;
			find_member(generator, structure, intern(std::string("variant")), variant_offset, variant_type, path);
			find_member(generator, structure, intern(std::string("base_type")), base_offset, base_type, path);
			find_member(generator, structure, intern(std::string("is_distinct")), distinct_offset, distinct_type, path);
			const auto unaliased = [&](ast::Node* argument) {
				mlir::Value slot = make_slot(generator, BUILTIN_rawptr);
				const CheckedNode* found = checked(generator, argument);
				store(generator, found != nullptr && ValueKind::TYPE == found->kind ? type_descriptor(generator, found->type)
					: value_of(generator, emit_expression(generator, argument, BUILTIN_type)), slot);
				emit_loop(generator, true, [&]() {
					mlir::Value at = load(generator, BUILTIN_rawptr, slot);
					// compiler.TypeInfoVariant.ALIAS is its first member, 0
					mlir::Value variant = load(generator, variant_type, offset_address(generator, at, variant_offset));
					mlir::Value is_alias = LLVM::ICmpOp::create(generator.builder, generator.loc, LLVM::ICmpPredicate::eq, variant,
						constant_int(generator, variant.getType(), 0));
					emit_if(generator, negate(generator, is_alias), [&]() {
						emit_break(generator, 1);
						return true;
					}, nullptr);
					mlir::Value distinct = load(generator, distinct_type, offset_address(generator, at, distinct_offset));
					emit_if(generator, distinct, [&]() {
						emit_break(generator, 1);
						return true;
					}, nullptr);
					store(generator, load(generator, BUILTIN_rawptr, offset_address(generator, at, base_offset)), slot);
					return false;
				});
				return load(generator, BUILTIN_rawptr, slot);
			};
			mlir::Value a = unaliased(arguments[0]);
			mlir::Value b = unaliased(arguments[1]);
			return value(LLVM::ICmpOp::create(generator.builder, generator.loc, LLVM::ICmpPredicate::eq, a, b), BUILTIN_bool);
		}
		if ((name == "real" || name == "imag" || name == "jmag" || name == "kmag" || name == "conj" || name == "abs") && arguments.size() == 1) {
			return emit_number_builtin(generator, paren, name, arguments[0]);
		}
		// A matrix's transpose, and an identity matrix: ones where row is column, zeros elsewhere (docs/types.md, Matrices)
		if ((name == "transpose" || name == "identity") && arguments.size() == 1) {
			TypeInfo* result_type = type_at(generator, paren, nullptr);
			auto result = static_cast<TypeInfoMatrix const*>(base(result_type));
			mlir::Value elements = zero_of(generator, llvm_type(generator, result_type));
			if (name == "identity") {
				mlir::Value one = convert(generator, constant_int(generator, integer_type(generator, 4), 1), BUILTIN_i32, result->element_type);
				for (size_t i = 0; i < std::min(result->rows, result->columns); ++i) {
					elements = insert(generator, elements, one, { static_cast<int64_t>(i * result->rows + i) });
				}
				return value(elements, result_type);
			}
			mlir::Value source = value_of(generator, emit_expression(generator, arguments[0], nullptr));
			// The source is columns × rows: its (column, row) is the result's (row, column)
			for (size_t row = 0; row < result->rows; ++row) {
				for (size_t column = 0; column < result->columns; ++column) {
					elements = insert(generator, elements, extract(generator, source, static_cast<int64_t>(row * result->columns + column)),
						{ static_cast<int64_t>(column * result->rows + row) });
				}
			}
			return value(elements, result_type);
		}
		if ((name == "size_of" || name == "align_of" || name == "offset_of") && !arguments.empty()) {
			const Emitted given = emit_expression(generator, arguments[0], nullptr);
			// size_of a type value, like a #constraint's T: the size its description holds (base/compiler's TypeInfo)
			if (name == "size_of" && ValueKind::TYPE != given.kind && is_variant(given.type, TypeInfoVariant::TYPE)) {
				Declaration* info = base_declaration_named(generator, "compiler", "TypeInfo");
				size_t offset = 0;
				TypeInfo* member_type = nullptr;
				std::vector<int64_t> path;
				if (info == nullptr || !is_variant(info->type_value, TypeInfoVariant::STRUCT)
					|| !find_member(generator, static_cast<TypeInfoStruct const*>(base(info->type_value)), intern(std::string("size")), offset, member_type, path)) {
					unsupported(generator, paren, "base/compiler's TypeInfo isn't what the compiler expects");
					return value(zero_of(generator, usize_type(generator)), BUILTIN_usize);
				}
				return value(load(generator, BUILTIN_usize, offset_address(generator, value_of(generator, given), offset)), BUILTIN_usize);
			}
			TypeInfo const* of = given.type;
			int64_t number = 0;
			if (of != nullptr && name == "size_of") {
				number = static_cast<int64_t>(of->size);
			}
			else if (of != nullptr && name == "align_of") {
				number = static_cast<int64_t>(of->alignment);
			}
			else if (of != nullptr && arguments.size() == 2 && is_variant(of, TypeInfoVariant::STRUCT)) {
				size_t offset = 0;
				TypeInfo* member_type = nullptr;
				std::vector<int64_t> path;
				find_member(generator, static_cast<TypeInfoStruct const*>(base(of)), arguments[1]->value.value, offset, member_type, path);
				number = static_cast<int64_t>(offset);
			}
			return value(constant_int(generator, usize_type(generator), number), BUILTIN_usize);
		}
		/*
		 * The most or least an integer, character or float type holds: for a float, its largest finite
		 * value, and the most negative one
		 */
		if ((name == "max_value" || name == "min_value") && arguments.size() == 1) {
			TypeInfo* of = emit_expression(generator, arguments[0], nullptr).type;
			const bool most = name == "max_value";
			mlir::Type type = of != nullptr ? llvm_type(generator, of) : mlir::Type();
			if (of != nullptr && (is_variant(of, TypeInfoVariant::INTEGER) || is_variant(of, TypeInfoVariant::CHAR)) && type.isInteger()) {
				const unsigned bits = type.getIntOrFloatBitWidth();
				const bool is_signed = is_variant(of, TypeInfoVariant::INTEGER) && static_cast<TypeInfoInteger const*>(base(of))->is_signed;
				const llvm::APInt limit = is_signed ? (most ? llvm::APInt::getSignedMaxValue(bits) : llvm::APInt::getSignedMinValue(bits))
					: (most ? llvm::APInt::getMaxValue(bits) : llvm::APInt::getMinValue(bits));
				return value(LLVM::ConstantOp::create(generator.builder, generator.loc, type, generator.builder.getIntegerAttr(type, limit)), of);
			}
			if (of != nullptr && is_float(of)) {
				auto float_type = llvm::cast<mlir::FloatType>(type);
				const llvm::APFloat limit = llvm::APFloat::getLargest(float_type.getFloatSemantics(), !most);
				return value(LLVM::ConstantOp::create(generator.builder, generator.loc, type, generator.builder.getFloatAttr(type, limit)), of);
			}
			unsupported(generator, paren, std::format("{} of {} can't be generated yet", name, of != nullptr ? to_string(of) : "this"));
			TypeInfo* placeholder = of != nullptr ? of : BUILTIN_int;
			return value(zero_of(generator, llvm_type(generator, placeholder)), placeholder);
		}
		unsupported(generator, paren, std::format("{} can't be generated yet", name));
		return value(zero_of(generator, usize_type(generator)), BUILTIN_usize);
	}

	// ---------------------------------------------------------------------------------------------
	// Intrinsics: declarations without a body in base, which compile to instructions

	// The ordering an atomic's name ends with, which is taken off it: none is sequentially consistent.
	static LLVM::AtomicOrdering ordering_suffix(std::string_view& name) {
		const std::pair<std::string_view, LLVM::AtomicOrdering> suffixes[] = {
			{ "_acquire_release", LLVM::AtomicOrdering::acq_rel },
			{ "_acquire", LLVM::AtomicOrdering::acquire },
			{ "_release", LLVM::AtomicOrdering::release },
			{ "_no_fence", LLVM::AtomicOrdering::monotonic },
			{ "_sequentially_consistent", LLVM::AtomicOrdering::seq_cst },
		};
		for (const auto& [suffix, ordering] : suffixes) {
			if (name.ends_with(suffix)) {
				name.remove_suffix(suffix.size());
				return ordering;
			}
		}
		return LLVM::AtomicOrdering::seq_cst;
	}

	// What a compare-exchange that fails orders: no release, since it stores nothing.
	static LLVM::AtomicOrdering failure_ordering(LLVM::AtomicOrdering ordering) {
		return LLVM::AtomicOrdering::acq_rel == ordering ? LLVM::AtomicOrdering::acquire
			: LLVM::AtomicOrdering::release == ordering ? LLVM::AtomicOrdering::monotonic
			: ordering;
	}

	// One instruction, or a few, as inline assembly (AT&T syntax), which the optimizer keeps.
	static mlir::Value assembly(Generator& generator, mlir::Type result, const std::vector<mlir::Value>& operands,
		std::string_view text, std::string_view constraints) {

		auto op = LLVM::InlineAsmOp::create(generator.builder, generator.loc, result, operands, text, constraints, true, false,
			LLVM::tailcallkind::TailCallKind::None, false, LLVM::AsmDialectAttr(), mlir::ArrayAttr());
		return result ? static_cast<mlir::Value>(op.getRes()) : mlir::Value();
	}

	// Memcheck's requests (valgrind/memcheck.h): ('M' << 24 | 'C' << 16) + 1 and + 2.
	constexpr int64_t MEMCHECK_MAKE_MEM_UNDEFINED = 0x4d43'0001;
	constexpr int64_t MEMCHECK_MAKE_MEM_DEFINED = 0x4d43'0002;

	/*
	 * A Valgrind client request about size bytes at address (valgrind.h, amd64): rax points at the
	 * request and its five arguments, and four rotations of rdi that come to nothing, then xchg of rbx
	 * with itself, are what Valgrind looks for. Outside Valgrind, nothing happens.
	 */
	static void valgrind_request(Generator& generator, int64_t request, mlir::Value address, size_t size) {
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		mlir::Type i64 = integer_type(generator, 8);
		mlir::Value arguments = make_raw_slot(generator, LLVM::LLVMArrayType::get(i64, 6), 8);
		const mlir::Value words[6] = { constant_int(generator, i64, request), LLVM::PtrToIntOp::create(b, l, i64, address),
			constant_int(generator, i64, static_cast<int64_t>(size)), constant_int(generator, i64, 0), constant_int(generator, i64, 0),
			constant_int(generator, i64, 0) };
		for (size_t i = 0; i < 6; ++i) {
			LLVM::StoreOp::create(b, l, words[i], offset_address(generator, arguments, 8 * i));
		}
		assembly(generator, i64, { arguments, constant_int(generator, i64, 0) },
			"rolq $$3, %rdi; rolq $$13, %rdi; rolq $$61, %rdi; rolq $$51, %rdi; xchgq %rbx, %rbx",
			"={dx},{ax},0,~{cc},~{memory}");
	}

	// Two 32-bit halves, like edx:eax, as one 64-bit value.
	static mlir::Value join_halves(Generator& generator, mlir::Value low, mlir::Value high) {
		mlir::Type i64 = integer_type(generator, 8);
		mlir::Value wide_low = LLVM::ZExtOp::create(generator.builder, generator.loc, i64, low);
		mlir::Value wide_high = LLVM::ZExtOp::create(generator.builder, generator.loc, i64, high);
		mlir::Value shifted = LLVM::ShlOp::create(generator.builder, generator.loc, wide_high, constant_int(generator, i64, 32));
		return LLVM::OrOp::create(generator.builder, generator.loc, shifted, wide_low);
	}

	static mlir::Value low_half(Generator& generator, mlir::Value v) {
		return LLVM::TruncOp::create(generator.builder, generator.loc, integer_type(generator, 4), v);
	}

	static mlir::Value high_half(Generator& generator, mlir::Value v) {
		mlir::Value shifted = LLVM::LShrOp::create(generator.builder, generator.loc, v, constant_int(generator, v.getType(), 32));
		return LLVM::TruncOp::create(generator.builder, generator.loc, integer_type(generator, 4), shifted);
	}

	// Two 32-bit results of one instruction, like rdmsr's edx:eax, joined.
	static mlir::Value pair_result(Generator& generator, const std::vector<mlir::Value>& operands, std::string_view text,
		std::string_view constraints) {

		mlir::Type i32 = integer_type(generator, 4);
		mlir::Value both = assembly(generator, LLVM::LLVMStructType::getLiteral(generator.context, { i32, i32 }), operands,
			text, constraints);
		return join_halves(generator, extract(generator, both, 0), extract(generator, both, 1));
	}

	static Emitted intrinsic_value(mlir::Value v, TypeInfoFunction const* function) {
		return value(v, function->output.empty() ? nullptr : function->output[0].type);
	}

	struct PortAccess {
		std::string_view name;
		std::string_view instruction;
		std::string_view constraints;
		size_t bytes;
	};

	/*
	 * An AArch64 instruction (base/intrinsics/aarch64). Returns false for a name that isn't one of them, or
	 * isn't generated yet.
	 */
	// A system register's name as the assembler takes any of them, from its encoding (aarch64.SystemRegister).
	static std::string system_register_name(uint64_t encoding) {
		return std::format("s{}_{}_c{}_c{}_{}", (encoding >> 14) & 3, (encoding >> 11) & 7, (encoding >> 7) & 15,
			(encoding >> 3) & 15, encoding & 7);
	}

	/*
	 * An AArch64 instruction (base/intrinsics/aarch64), with what's encoded in it from the compile-time
	 * arguments called was instantiated with. Returns false for a name that isn't one of them.
	 */
	static bool emit_aarch64(Generator& generator, std::string_view name, Declaration* called, const std::vector<mlir::Value>& arguments,
		TypeInfoFunction const* function, Emitted& result) {

		mlir::Type i64 = integer_type(generator, 8);
		auto generic_integer = [&](size_t index) {
			const ConstantValue& constant = called->generic_values[index];
			return static_cast<uint64_t>(ConstantValue::Kind::ENUM_MEMBER == constant.kind
				? enum_value(function->input[index].type, intern(constant.member)) : constant.integer);
		};
		auto generic_member = [&](size_t index) { return called->generic_values[index].member; };
		auto instruction = [&](const std::string& text, const std::vector<mlir::Value>& operands = {}) {
			std::string constraints;
			for (size_t i = 0; i < operands.size(); ++i) {
				constraints += "r,";
			}
			assembly(generator, mlir::Type(), operands, text, constraints + "~{memory}");
		};
		const size_t generics = called->generic_values.size();
		if (name.starts_with("read_system_register") && generics >= 1) {
			uint64_t encoding = generic_integer(0);
			if (generics == 5) {
				encoding = generic_integer(0) << 14 | generic_integer(1) << 11 | generic_integer(2) << 7 | generic_integer(3) << 3
					| generic_integer(4);
			}
			result = intrinsic_value(assembly(generator, i64, {}, std::format("mrs $0, {}", system_register_name(encoding)),
				"=r,~{memory}"), function);
			return true;
		}
		if (name.starts_with("write_system_register") && generics >= 1) {
			uint64_t encoding = generic_integer(0);
			if (generics == 5) {
				encoding = generic_integer(0) << 14 | generic_integer(1) << 11 | generic_integer(2) << 7 | generic_integer(3) << 3
					| generic_integer(4);
			}
			instruction(std::format("msr {}, $0", system_register_name(encoding)), { arguments.back() });
			return true;
		}
		if ((name.starts_with("daif_set[") || name.starts_with("daif_clear[")) && generics == 1) {
			instruction(std::format("msr {}, #{}", name.starts_with("daif_set") ? "daifset" : "daifclr", generic_integer(0) & 15));
			return true;
		}
		if ((name.starts_with("dsb[") || name.starts_with("dmb[")) && generics == 1) {
			std::string domain = generic_member(0);
			std::transform(domain.begin(), domain.end(), domain.begin(), [](char c) { return static_cast<char>(std::tolower(c)); });
			instruction(std::format("{} {}", name.substr(0, 3), domain));
			return true;
		}
		if (name.starts_with("brk[") && generics == 1) {
			instruction(std::format("brk #{}", generic_integer(0) & 0xffff));
			return true;
		}
		// One instruction named after the function, with no operands or with the one it takes
		if (name == "enter") {
			assembly(generator, mlir::Type(), arguments, "msr mair_el1, x0\n\tmsr tcr_el1, x1\n\tmsr ttbr0_el1, x2\n\tmsr ttbr1_el1, x3\n\tisb\n\ttlbi vmalle1\n\tdsb nsh\n\tisb\n\tmov sp, x4\n\tmov x0, x6\n\tmov x29, xzr\n\tmov x30, xzr\n\tbr x5",
				"{x0},{x1},{x2},{x3},{x4},{x5},{x6},~{memory}");
			return true;
		}
		// x0 in and out, x1 to x3 in, and every register PSCI may change, as the SMC Calling Convention says
		if (name == "hvc" || name == "smc") {
			result = intrinsic_value(assembly(generator, integer_type(generator, 8), arguments, std::format("{} #0", name),
				"={x0},{x0},{x1},{x2},{x3},~{x4},~{x5},~{x6},~{x7},~{x8},~{x9},~{x10},~{x11},~{x12},~{x13},~{x14},~{x15},~{x16},~{x17},~{memory}"),
				function);
			return true;
		}
		if (name == "isb" || name == "wfi" || name == "wfe" || name == "sev" || name == "sevl" || name == "ic_iallu"
			|| name == "ic_ialluis" || name == "tlbi_vmalle1" || name == "tlbi_vmalle1is") {
			std::string text(name);
			std::replace(text.begin(), text.end(), '_', ' ');
			instruction(text);
			return true;
		}
		if (name.starts_with("tlbi_") || name.starts_with("dc_") || name.starts_with("ic_") || name.starts_with("at_")) {
			std::string text(name);
			const size_t space = text.find('_');
			text[space] = ' ';
			instruction(text + ", $0", { arguments[0] });
			return true;
		}
		if (name == "rndr" || name == "rndrrs") {
			// The value, and whether it was ready: Z is set when it wasn't
			mlir::Value both = assembly(generator, LLVM::LLVMStructType::getLiteral(generator.context, { i64, i64 }), {},
				std::format("mrs $0, {}\n\tcset $1, ne", system_register_name(name == "rndr" ? 0xd920 : 0xd921)), "=r,=r,~{memory},~{cc}");
			TypeInfo* type = function->output[0].type;
			mlir::Value ready = LLVM::ICmpOp::create(generator.builder, generator.loc, LLVM::ICmpPredicate::ne,
				extract(generator, both, 1), constant_int(generator, i64, 0));
			mlir::Value some = make_variant(generator, type, 0, { extract(generator, both, 0) }, { BUILTIN_u64 });
			mlir::Value none = make_variant(generator, type, variant_named(type, "None"), {}, {});
			result = value(LLVM::SelectOp::create(generator.builder, generator.loc, ready, some, none), type);
			return true;
		}
		if (name == "system_call") {
			// x0, x1 and x2 go in as arguments and come back as results
			mlir::Value all = assembly(generator, LLVM::LLVMStructType::getLiteral(generator.context, { i64, i64, i64 }), arguments,
				"svc #0", "={x0},={x1},={x2},{x8},0,1,2,{x3},{x4},{x5},~{memory}");
			TypeInfo* type = function->output[0].type;
			mlir::Value registers = zero_of(generator, llvm_type(generator, type));
			const std::vector<int64_t> elements = generator.member_elements[static_cast<TypeInfoStruct const*>(base(type))];
			for (size_t i = 0; i < 3 && i < elements.size(); ++i) {
				registers = insert(generator, registers, extract(generator, all, static_cast<int64_t>(i)), { elements[i] });
			}
			result = value(registers, type);
			return true;
		}
		if (name == "save_fp_simd" || name == "restore_fp_simd") {
			/*
			 * STP or LDP of q registers, signed offset (opc 10): 0xad000000, or 0xad400000 for a load, with the offset
			 * in 16s in bits 15 to 21, then Rt2, Rn (x0, so 0) and Rt; then FPCR and FPSR after them, at 512
			 */
			const bool save = name == "save_fp_simd";
			std::string text;
			if (!save) {
				text += "ldr x1, [x0, #512]\n\tldr x2, [x0, #520]\n\tmsr s3_3_c4_c4_0, x1\n\tmsr s3_3_c4_c4_1, x2\n\t";
			}
			for (uint32_t pair = 0; pair < 16; ++pair) {
				const uint32_t base_encoding = save ? 0xad000000u : 0xad400000u;
				const uint32_t encoding = base_encoding | ((pair * 2) << 15) | ((pair * 2 + 1) << 10) | (pair * 2);
				text += std::format(".inst {:#010x}\n\t", encoding);
			}
			if (save) {
				text += "mrs x1, s3_3_c4_c4_0\n\tmrs x2, s3_3_c4_c4_1\n\tstr x1, [x0, #512]\n\tstr x2, [x0, #520]";
			}
			assembly(generator, mlir::Type(), { arguments[0] }, text, "{x0},~{x1},~{x2},~{memory}");
			return true;
		}
		if (name == "write_sp_el1") {
			instruction("msr spsel, #1\n\tmov sp, $0\n\tmsr spsel, #0", { arguments[0] });
			return true;
		}
		if (name == "semihosting") {
			result = intrinsic_value(assembly(generator, i64, arguments, "hlt #0xf000", "={x0},{x0},{x1},~{memory}"), function);
			return true;
		}

		if (name == "syscall") {
			// Linux's convention: the number in x8, up to six arguments in x0 to x5, the result in x0
			std::vector<mlir::Value> operands(arguments.begin() + 1, arguments.end());
			operands.push_back(arguments[0]);
			result = intrinsic_value(assembly(generator, i64, operands, "svc #0",
				"={x0},{x0},{x1},{x2},{x3},{x4},{x5},{x8},~{memory}"), function);
			return true;
		}
		if (name == "clone_thread") {
			/*
			 * As on x86-64: a stub leaves entry and argument at the top of the child's stack, and the child
			 * calls entry there. Linux's clone takes flags, stack, parent_tid, tls and child_tid, in that order
			 */
			constexpr const char* CLONE_SYMBOL = "hemera.clone_thread";
			if (!generator.module.lookupSymbol<LLVM::LLVMFuncOp>(CLONE_SYMBOL)) {
				generator.module_assembly.push_back(std::format(
					"\t.text\n\t.p2align 4\n{}:\n"
					"\tsub x1, x1, #16\n\tstp x4, x5, [x1]\n"
					"\tmov x4, x3\n\tmov x3, xzr\n\tmov x8, #220\n\tsvc #0\n"
					"\tcbnz x0, 1f\n"
					"\tmov x29, xzr\n\tmov x30, xzr\n\tldp x9, x0, [sp], #16\n\tblr x9\n\tbrk #1\n"
					"1:\n\tret\n", CLONE_SYMBOL));
			}
			mlir::Type pointer = pointer_type(generator);
			LLVM::LLVMFuncOp clone = assembly_function(generator, CLONE_SYMBOL,
				LLVM::LLVMFunctionType::get(i64, { i64, pointer, pointer, pointer, pointer, pointer }));
			clone.setCConv(LLVM::cconv::CConv::C);
			auto call = LLVM::CallOp::create(generator.builder, generator.loc, clone, arguments);
			call.setCConv(LLVM::cconv::CConv::C);
			result = intrinsic_value(call.getResult(), function);
			return true;
		}
		return false;
	}

	/*
	 * A RISC-V instruction (base/intrinsics/riscv64). Returns false for a name that isn't one of them, or isn't
	 * generated yet.
	 */
	static bool emit_riscv64(Generator& generator, std::string_view name, Declaration* called, const std::vector<mlir::Value>& arguments,
		TypeInfoFunction const* function, Emitted& result) {

		mlir::Type i64 = integer_type(generator, 8);
		auto generic_integer = [&](size_t index) {
			const ConstantValue& constant = called->generic_values[index];
			return static_cast<uint64_t>(ConstantValue::Kind::ENUM_MEMBER == constant.kind
				? enum_value(function->input[index].type, intern(constant.member)) : constant.integer);
		};
		auto instruction = [&](const std::string& text, const std::vector<mlir::Value>& operands = {}) {
			std::string constraints;
			for (size_t i = 0; i < operands.size(); ++i) {
				constraints += "r,";
			}
			assembly(generator, mlir::Type(), operands, text, constraints + "~{memory}");
		};
		// Registers' values in a struct of the function's result type, from the first of all's members on
		auto registers_into = [&](mlir::Value all, size_t count) {
			TypeInfo* type = function->output[0].type;
			mlir::Value registers = zero_of(generator, llvm_type(generator, type));
			const std::vector<int64_t> elements = generator.member_elements[static_cast<TypeInfoStruct const*>(base(type))];
			for (size_t i = 0; i < count && i < elements.size(); ++i) {
				registers = insert(generator, registers, extract(generator, all, static_cast<int64_t>(i)), { elements[i] });
			}
			return value(registers, type);
		};
		const size_t generics = called->generic_values.size();
		// A control and status register, by its number, which the assembler takes as well as its name
		if (generics == 1 && name.starts_with("csrr[")) {
			result = intrinsic_value(assembly(generator, i64, {}, std::format("csrr $0, {:#x}", generic_integer(0) & 0xfff),
				"=r,~{memory}"), function);
			return true;
		}
		if (generics == 1 && name.starts_with("csrw[")) {
			instruction(std::format("csrw {:#x}, $0", generic_integer(0) & 0xfff), { arguments.back() });
			return true;
		}
		if (generics == 1 && (name.starts_with("csrrw[") || name.starts_with("csrrs[") || name.starts_with("csrrc["))) {
			result = intrinsic_value(assembly(generator, i64, { arguments.back() },
				std::format("{} $0, {:#x}, $1", name.substr(0, 5), generic_integer(0) & 0xfff), "=r,r,~{memory}"), function);
			return true;
		}
		if (generics == 2 && name.starts_with("fence[")) {
			auto kinds = [](uint64_t bits) {
				std::string text;
				for (const auto& [bit, letter] : { std::pair{ 8, 'i' }, { 4, 'o' }, { 2, 'r' }, { 1, 'w' } }) {
					if ((bits & static_cast<uint64_t>(bit)) != 0) {
						text += letter;
					}
				}
				return text;
			};
			instruction(std::format("fence {}, {}", kinds(generic_integer(0)), kinds(generic_integer(1))));
			return true;
		}
		// Zkr's seed (CSR 0x015), which only csrrw reads
		if (name == "seed") {
			result = intrinsic_value(assembly(generator, i64, {}, "csrrw $0, 0x15, zero", "=r,~{memory}"), function);
			return true;
		}
		if (name == "read_tp") {
			result = intrinsic_value(assembly(generator, pointer_type(generator), {}, "mv $0, tp", "=r,~{memory}"), function);
			return true;
		}
		if (name == "write_tp") {
			instruction("mv tp, $0", { arguments[0] });
			return true;
		}
		/*
		 * A thread's floating-point and vector registers, for a kernel switching threads: D and V turned on for these
		 * instructions alone, as a kernel is built without them. The area is a0's; the temporaries they use are clobbered.
		 * Floating point: f0 to f31, then fcsr at 256. Vectors: v0 to v31, vlenb bytes each, by whole groups of eight,
		 * then vstart, vtype, vl and vcsr, which a restore puts back last, vsetvl first. vstart is 0 for the whole-register
		 * stores and loads, which skip the bytes below it: a save of a thread trapped mid-instruction would lose them, and
		 * a restore would leave whatever the hart's last thread had in them.
		 */
		if (name == "save_floating" || name == "restore_floating") {
			const bool save = name == "save_floating";
			std::string text = ".option push\n\t.option arch, +d\n\t";
			if (!save) {
				text += "ld t0, 256(a0)\n\tfscsr t0\n\t";
			}
			for (int i = 0; i < 32; ++i) {
				text += std::format("{} f{}, {}(a0)\n\t", save ? "fsd" : "fld", i, i * 8);
			}
			if (save) {
				text += "frcsr t0\n\tsd t0, 256(a0)\n\t";
			}
			text += ".option pop";
			assembly(generator, mlir::Type(), arguments, text, "{x10},~{x5},~{memory}");
			return true;
		}
		if (name == "save_vector" || name == "restore_vector") {
			const bool save = name == "save_vector";
			std::string text = ".option push\n\t.option arch, +v\n\tcsrr t4, vlenb\n\tslli t4, t4, 3\n\tmv t5, a0\n\t";
			if (save) {
				text += "csrr t0, vl\n\tcsrr t1, vtype\n\tcsrr t2, vstart\n\tcsrr t3, vcsr\n\t";
			}
			text += "csrw vstart, zero\n\t";
			for (int group = 0; group < 4; ++group) {
				text += std::format("{} v{}, (t5)\n\tadd t5, t5, t4\n\t", save ? "vs8r.v" : "vl8re8.v", group * 8);
			}
			if (save) {
				text += "sd t2, 0(t5)\n\tsd t1, 8(t5)\n\tsd t0, 16(t5)\n\tsd t3, 24(t5)\n\t";
			}
			else {
				text += "ld t2, 0(t5)\n\tld t1, 8(t5)\n\tld t0, 16(t5)\n\tld t3, 24(t5)\n\tvsetvl zero, t0, t1\n\t";
				text += "csrw vstart, t2\n\tcsrw vcsr, t3\n\t";
			}
			text += ".option pop";
			assembly(generator, mlir::Type(), arguments, text, "{x10},~{x5},~{x6},~{x7},~{x28},~{x29},~{x30},~{memory}");
			return true;
		}
		/*
		 * fence.i and pause as their encodings, which assemble whatever the target's features: Zifencei isn't in RVA23,
		 * and a kernel may leave Zihintpause out
		 */
		const std::pair<std::string_view, std::string_view> plain[] = {
			{ "fence_i", ".4byte 0x0000100f" }, { "pause", ".4byte 0x0100000f" }, { "wfi", "wfi" }, { "ebreak", "ebreak" },
			{ "sfence_vma_all", "sfence.vma" },
		};
		for (const auto& [intrinsic, text] : plain) {
			if (name == intrinsic) {
				instruction(std::string(text));
				return true;
			}
		}
		if (name == "sfence_vma") {
			instruction("sfence.vma $0, $1", { arguments[0], arguments[1] });
			return true;
		}
		if (name == "sfence_vma_address") {
			instruction("sfence.vma $0, zero", { arguments[0] });
			return true;
		}
		if (name == "sfence_vma_asid") {
			instruction("sfence.vma zero, $0", { arguments[0] });
			return true;
		}
		// The SBI: the extension in a7, the function in a6, arguments in a0 to a5, the error and value in a0 and a1
		if (name == "sbi_call") {
			std::vector<mlir::Value> operands(arguments.begin() + 2, arguments.end());
			operands.push_back(arguments[1]);
			operands.push_back(arguments[0]);
			mlir::Value both = assembly(generator, LLVM::LLVMStructType::getLiteral(generator.context, { i64, i64 }), operands,
				"ecall", "={x10},={x11},0,1,{x12},{x13},{x14},{x15},{x16},{x17},~{memory}");
			result = registers_into(both, 2);
			return true;
		}
		if (name == "system_call") {
			// a0, a1 and a2 go in as arguments and come back as results
			mlir::Value all = assembly(generator, LLVM::LLVMStructType::getLiteral(generator.context, { i64, i64, i64 }), arguments,
				"ecall", "={x10},={x11},={x12},{x17},0,1,2,{x13},{x14},{x15},~{memory}");
			result = registers_into(all, 3);
			return true;
		}
		if (name == "enter") {
			assembly(generator, mlir::Type(), arguments,
				"csrw satp, a0\n\tsfence.vma\n\tmv sp, a1\n\tmv a0, a3\n\tli s0, 0\n\tli ra, 0\n\tjr a2",
				"{x10},{x11},{x12},{x13},~{memory}");
			return true;
		}
		/*
		 * Semihosting's marked ebreak: uncompressed, between slli and srai of zero, 16-byte aligned so the three are
		 * in one page, where a debugger or QEMU reads them
		 */
		if (name == "semihosting") {
			result = intrinsic_value(assembly(generator, i64, arguments,
				".option push\n\t.option norvc\n\t.p2align 4\n\tslli zero, zero, 0x1f\n\tebreak\n\tsrai zero, zero, 7\n\t.option pop",
				"={x10},{x10},{x11},~{memory}"), function);
			return true;
		}
		if (name == "syscall") {
			// Linux's convention: the number in a7, up to six arguments in a0 to a5, the result in a0
			std::vector<mlir::Value> operands(arguments.begin() + 1, arguments.end());
			operands.push_back(arguments[0]);
			result = intrinsic_value(assembly(generator, i64, operands, "ecall",
				"={x10},{x10},{x11},{x12},{x13},{x14},{x15},{x17},~{memory}"), function);
			return true;
		}
		if (name == "clone_thread") {
			/*
			 * As on AArch64: a stub leaves entry and argument at the top of the child's stack, and the child
			 * calls entry there. Linux's clone takes flags, stack, parent_tid, tls and child_tid, in that order
			 */
			constexpr const char* CLONE_SYMBOL = "hemera.clone_thread";
			if (!generator.module.lookupSymbol<LLVM::LLVMFuncOp>(CLONE_SYMBOL)) {
				generator.module_assembly.push_back(std::format(
					"\t.text\n\t.p2align 2\n{}:\n"
					"\taddi a1, a1, -16\n\tsd a4, 0(a1)\n\tsd a5, 8(a1)\n"
					"\tmv a4, a3\n\tli a3, 0\n\tli a7, 220\n\tecall\n"
					"\tbnez a0, 1f\n"
					"\tli s0, 0\n\tli ra, 0\n\tld t0, 0(sp)\n\tld a0, 8(sp)\n\taddi sp, sp, 16\n\tjalr t0\n\tebreak\n"
					"1:\n\tret\n", CLONE_SYMBOL));
			}
			mlir::Type pointer = pointer_type(generator);
			LLVM::LLVMFuncOp clone = assembly_function(generator, CLONE_SYMBOL,
				LLVM::LLVMFunctionType::get(i64, { i64, pointer, pointer, pointer, pointer, pointer }));
			clone.setCConv(LLVM::cconv::CConv::C);
			auto call = LLVM::CallOp::create(generator.builder, generator.loc, clone, arguments);
			call.setCConv(LLVM::cconv::CConv::C);
			result = intrinsic_value(call.getResult(), function);
			return true;
		}
		return false;
	}

	/*
	 * An x86-64 instruction (base/intrinsics/x86_64). Returns false for a name that isn't one of
	 * them, or isn't generated yet.
	 */
	static bool emit_x86_64(Generator& generator, std::string_view name, const std::vector<mlir::Value>& arguments,
		TypeInfoFunction const* function, Emitted& result) {

		mlir::Type i8 = integer_type(generator, 1);
		mlir::Type i32 = integer_type(generator, 4);
		mlir::Type i64 = integer_type(generator, 8);
		const std::pair<std::string_view, std::string_view> plain[] = {
			{ "cli", "cli" }, { "sti", "sti" }, { "hlt", "hlt" }, { "pause", "pause" }, { "swapgs", "swapgs" }, { "mfence", "mfence" },
		};
		for (const auto& [intrinsic, instruction] : plain) {
			if (name == intrinsic) {
				assembly(generator, mlir::Type(), {}, instruction, "~{memory}");
				return true;
			}
		}
		if (name == "read_rflags") {
			result = intrinsic_value(assembly(generator, i64, {}, "pushfq\n\tpopq $0", "=r,~{memory}"), function);
			return true;
		}
		if (name == "lgdt" || name == "lidt") {
			assembly(generator, mlir::Type(), arguments, name == "lgdt" ? "lgdt ($0)" : "lidt ($0)", "r,~{memory}");
			return true;
		}
		if (name == "ltr") {
			assembly(generator, mlir::Type(), arguments, "ltr $0", "r,~{memory}");
			return true;
		}
		if (name == "load_segments") {
			// The data segments, then cs with a far return to the next instruction
			std::vector<mlir::Value> selectors{
				LLVM::ZExtOp::create(generator.builder, generator.loc, i64, arguments[0]),
				LLVM::ZExtOp::create(generator.builder, generator.loc, i64, arguments[1]),
			};
			assembly(generator, mlir::Type(), selectors,
				"movw ${1:w}, %ds\n\tmovw ${1:w}, %es\n\tmovw ${1:w}, %fs\n\tmovw ${1:w}, %gs\n\tmovw ${1:w}, %ss\n\t"
				"pushq $0\n\tleaq 1f(%rip), %rax\n\tpushq %rax\n\tlretq\n1:",
				"r,r,~{rax},~{memory}");
			return true;
		}
		const PortAccess port_reads[] = {
			{ "in_u8", "inb %dx, %al", "={al},{dx},~{memory}", 1 },
			{ "in_u16", "inw %dx, %ax", "={ax},{dx},~{memory}", 2 },
			{ "in_u32", "inl %dx, %eax", "={eax},{dx},~{memory}", 4 },
		};
		for (const PortAccess& access : port_reads) {
			if (name == access.name) {
				result = intrinsic_value(assembly(generator, integer_type(generator, access.bytes), arguments, access.instruction,
					access.constraints), function);
				return true;
			}
		}
		const PortAccess port_writes[] = {
			{ "out_u8", "outb %al, %dx", "{dx},{al},~{memory}", 1 },
			{ "out_u16", "outw %ax, %dx", "{dx},{ax},~{memory}", 2 },
			{ "out_u32", "outl %eax, %dx", "{dx},{eax},~{memory}", 4 },
		};
		for (const PortAccess& access : port_writes) {
			if (name == access.name) {
				assembly(generator, mlir::Type(), arguments, access.instruction, access.constraints);
				return true;
			}
		}
		if (name == "rdmsr") {
			result = intrinsic_value(pair_result(generator, arguments, "rdmsr", "={eax},={edx},{ecx},~{memory}"), function);
			return true;
		}
		if (name == "syscall") {
			result = intrinsic_value(assembly(generator, integer_type(generator, 8), arguments, "syscall",
				"={rax},{rax},{rdi},{rsi},{rdx},{r10},{r8},{r9},~{rcx},~{r11},~{memory}"), function);
			return true;
		}
		if (name == "system_call") {
			// rdx and r8 go in as arguments and come back as results
			mlir::Value all = assembly(generator, LLVM::LLVMStructType::getLiteral(generator.context, { i64, i64, i64 }), arguments,
				"syscall", "={rax},={rdx},={r8},0,{rdi},{rsi},1,{r10},2,{r9},~{rcx},~{r11},~{memory}");
			TypeInfo* type = function->output[0].type;
			mlir::Value registers = zero_of(generator, llvm_type(generator, type));
			const std::vector<int64_t> elements = generator.member_elements[static_cast<TypeInfoStruct const*>(base(type))];
			for (size_t i = 0; i < 3 && i < elements.size(); ++i) {
				registers = insert(generator, registers, extract(generator, all, static_cast<int64_t>(i)), { elements[i] });
			}
			result = value(registers, type);
			return true;
		}
		if (name == "clone_thread") {
			/*
			 * The child can't go on in this function, whose frame is on the parent's stack, so a stub
			 * leaves entry and argument at the top of the child's stack, and the child calls entry there
			 */
			constexpr const char* CLONE_SYMBOL = "hemera.clone_thread";
			if (!generator.module.lookupSymbol<LLVM::LLVMFuncOp>(CLONE_SYMBOL)) {
				generator.module_assembly.push_back(std::format(
					"\t.text\n\t.p2align 4\n{}:\n"
					"\tsubq $16, %rsi\n\tmovq %r8, (%rsi)\n\tmovq %r9, 8(%rsi)\n"
					"\tmovq %rcx, %r10\n\txorl %r8d, %r8d\n\tmovl $56, %eax\n\tsyscall\n"
					"\ttestq %rax, %rax\n\tjnz 1f\n"
					"\txorl %ebp, %ebp\n\tpopq %rax\n\tpopq %rdi\n\tandq $-16, %rsp\n\tcallq *%rax\n\tud2\n"
					"1:\n\tretq\n", CLONE_SYMBOL));
			}
			mlir::Type pointer = pointer_type(generator);
			mlir::Type word = integer_type(generator, 8);
			LLVM::LLVMFuncOp clone = assembly_function(generator, CLONE_SYMBOL,
				LLVM::LLVMFunctionType::get(word, { word, pointer, pointer, pointer, pointer, pointer }));
			clone.setCConv(LLVM::cconv::CConv::C);
			auto call = LLVM::CallOp::create(generator.builder, generator.loc, clone, arguments);
			call.setCConv(LLVM::cconv::CConv::C);
			result = intrinsic_value(call.getResult(), function);
			return true;
		}
		if (name == "read_gs_base") {
			// IA32_GS_BASE, which works whether or not FSGSBASE is enabled
			mlir::Value address = pair_result(generator, { constant_int(generator, i32, 0xC0000101) }, "rdmsr",
				"={eax},={edx},{ecx},~{memory}");
			result = intrinsic_value(LLVM::IntToPtrOp::create(generator.builder, generator.loc, pointer_type(generator), address),
				function);
			return true;
		}
		if (name == "wrmsr" || name == "xsetbv") {
			std::vector<mlir::Value> operands{ arguments[0], low_half(generator, arguments[1]), high_half(generator, arguments[1]) };
			assembly(generator, mlir::Type(), operands, name, "{ecx},{eax},{edx},~{memory}");
			return true;
		}
		if (name == "xgetbv") {
			result = intrinsic_value(pair_result(generator, arguments, "xgetbv", "={eax},={edx},{ecx},~{memory}"), function);
			return true;
		}
		if (name == "rdtsc") {
			result = intrinsic_value(pair_result(generator, {}, "rdtsc", "={eax},={edx},~{memory}"), function);
			return true;
		}
		// read_cr0 to read_cr4, and the debug registers read_dr0 to read_dr7
		if (name.starts_with("read_cr") || name.starts_with("read_dr")) {
			const std::string text = std::format("movq %{}, $0", name.substr(5));
			result = intrinsic_value(assembly(generator, i64, {}, text, "=r,~{memory}"), function);
			return true;
		}
		if (name.starts_with("write_cr") || name.starts_with("write_dr")) {
			const std::string text = std::format("movq $0, %{}", name.substr(6));
			assembly(generator, mlir::Type(), arguments, text, "r,~{memory}");
			return true;
		}
		if (name == "enter") {
			// The operands in registers the sequence doesn't overwrite before it's done with them
			assembly(generator, mlir::Type(), arguments,
				"movq $0, %cr3\n\tmovq $1, %rsp\n\txorl %ebp, %ebp\n\tpushq $$0\n\tmovq $3, %rdi\n\tjmpq *$2",
				"{rax},{rbx},{rcx},{rdx},~{memory}");
			return true;
		}
		if (name == "invlpg") {
			assembly(generator, mlir::Type(), arguments, "invlpg ($0)", "r,~{memory}");
			return true;
		}
		if (name == "clflush") {
			assembly(generator, mlir::Type(), arguments, "clflush ($0)", "r,~{memory}");
			return true;
		}
		if (name == "xsave" || name == "xsavec" || name == "xsaveopt" || name == "xrstor") {
			// The mask goes in edx:eax
			std::vector<mlir::Value> operands{ arguments[0], low_half(generator, arguments[1]), high_half(generator, arguments[1]) };
			assembly(generator, mlir::Type(), operands, std::format("{}64 ($0)", name), "r,{eax},{edx},~{memory}");
			return true;
		}
		if (name == "cpuid") {
			mlir::Value all = assembly(generator, LLVM::LLVMStructType::getLiteral(generator.context, { i32, i32, i32, i32 }),
				arguments, "cpuid", "={eax},={ebx},={ecx},={edx},{eax},{ecx},~{memory}");
			TypeInfo* type = function->output[0].type;
			mlir::Value registers = zero_of(generator, llvm_type(generator, type));
			const std::vector<int64_t> elements = generator.member_elements[static_cast<TypeInfoStruct const*>(base(type))];
			for (size_t i = 0; i < 4 && i < elements.size(); ++i) {
				registers = insert(generator, registers, extract(generator, all, static_cast<int64_t>(i)), { elements[i] });
			}
			result = value(registers, type);
			return true;
		}
		// AES-NI, PCLMULQDQ and the SHA extensions, as LLVM's intrinsics, so the optimizer knows what they do
		const std::pair<std::string_view, std::string_view> aes[] = {
			{ "aes_encrypt_round", "llvm.x86.aesni.aesenc" }, { "aes_encrypt_last", "llvm.x86.aesni.aesenclast" },
			{ "aes_decrypt_round", "llvm.x86.aesni.aesdec" }, { "aes_decrypt_last", "llvm.x86.aesni.aesdeclast" },
			{ "aes_inverse_mix", "llvm.x86.aesni.aesimc" }, { "aes_key_assist", "llvm.x86.aesni.aeskeygenassist" },
			{ "carryless_multiply", "llvm.x86.pclmulqdq" },
			{ "sha256_rounds2", "llvm.x86.sha256rnds2" }, { "sha256_message1", "llvm.x86.sha256msg1" },
			{ "sha256_message2", "llvm.x86.sha256msg2" },
		};
		for (const auto& [intrinsic, llvm_name] : aes) {
			if (name == intrinsic) {
				TypeInfo* type = function->output[0].type;
				auto call = LLVM::CallIntrinsicOp::create(generator.builder, generator.loc, llvm_type(generator, type),
					generator.builder.getStringAttr(llvm_name), arguments);
				result = value(call.getResult(0), type);
				return true;
			}
		}
		if (name == "rdrand" || name == "rdseed") {
			// The value, and whether the carry flag said it's ready
			mlir::Value both = assembly(generator, LLVM::LLVMStructType::getLiteral(generator.context, { i64, i8 }), {},
				std::format("{} $0\n\tsetc $1", name), "=r,=r,~{memory}");
			TypeInfo* type = function->output[0].type;
			mlir::Value ready = LLVM::ICmpOp::create(generator.builder, generator.loc, LLVM::ICmpPredicate::ne,
				extract(generator, both, 1), constant_int(generator, i8, 0));
			mlir::Value some = make_variant(generator, type, 0, { extract(generator, both, 0) }, { BUILTIN_u64 });
			mlir::Value none = make_variant(generator, type, variant_named(type, "None"), {}, {});
			result = value(LLVM::SelectOp::create(generator.builder, generator.loc, ready, some, none), type);
			return true;
		}
		return false;
	}

	/*
	 * An atomic load, store or read-modify-write, by its name: what it does and how it's ordered. A compare-exchange is
	 * ordered as failure when it fails, if given, or as its ordering's read (failure_ordering).
	 */
	static bool emit_atomic(Generator& generator, std::string_view name, TypeInfoFunction const* function,
		const std::vector<mlir::Value>& arguments, Emitted& result, std::optional<LLVM::AtomicOrdering> failure = std::nullopt) {

		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		const LLVM::AtomicOrdering ordering = ordering_suffix(name);
		bool weak = false;
		if (name.ends_with("_weak")) {
			name.remove_suffix(5);
			weak = true;
		}
		TypeInfo* result_type = function->output.empty() ? nullptr : function->output[0].type;
		TypeInfo const* target = static_cast<TypeInfoPointer const*>(base(function->input[0].type))->base_type;
		TypeInfo const* value_type = target != nullptr ? target : BUILTIN_rawptr;
		const unsigned alignment = static_cast<unsigned>(value_type->size);
		if (name.starts_with("atomic_load_")) {
			result = value(LLVM::LoadOp::create(b, l, llvm_type(generator, value_type), arguments[0], alignment, false, false, false,
				false, false, ordering), result_type);
			return true;
		}
		if (name.starts_with("atomic_store_")) {
			LLVM::StoreOp::create(b, l, arguments[1], arguments[0], alignment, false, false, false, ordering);
			return true;
		}
		if (name.starts_with("interlocked_compare_exchange_")) {
			// (old, success), the same struct as the function's two results
			auto exchange = LLVM::AtomicCmpXchgOp::create(b, l, arguments[0], arguments[2], arguments[1], ordering,
				failure.value_or(failure_ordering(ordering)), "", alignment, weak);
			result = value(exchange.getRes(), nullptr);
			result.kind = ValueKind::RESULTS;
			result.results = { function->output[0].type, function->output[1].type };
			return true;
		}
		const std::pair<std::string_view, LLVM::AtomicBinOp> operations[] = {
			{ "interlocked_exchange_add_", LLVM::AtomicBinOp::add },
			{ "interlocked_exchange_", LLVM::AtomicBinOp::xchg },
			{ "interlocked_and_", LLVM::AtomicBinOp::_and },
			{ "interlocked_or_", LLVM::AtomicBinOp::_or },
			{ "interlocked_xor_", LLVM::AtomicBinOp::_xor },
			{ "interlocked_increment_", LLVM::AtomicBinOp::add },
			{ "interlocked_decrement_", LLVM::AtomicBinOp::sub },
		};
		for (const auto& [prefix, operation] : operations) {
			if (!name.starts_with(prefix)) {
				continue;
			}
			// Increment and decrement change it by one; each gives the old value
			mlir::Value operand = arguments.size() > 1 ? arguments[1] : constant_int(generator, llvm_type(generator, value_type), 1);
			mlir::Value old = LLVM::AtomicRMWOp::create(b, l, operation, arguments[0], operand, ordering, "", alignment);
			result = value(old, result_type);
			return true;
		}
		return false;
	}

	/*
	 * A generic atomic's instance, like atomic_load[u32, ACQUIRE], as the name of the named form it does the same as,
	 * like atomic_load_T_acquire: what emit_atomic and emit_model_atomic go by, which is the operation and the ordering,
	 * from the ordering the call gave, its second compile-time parameter after T. Nothing for any other function.
	 */
	static std::optional<std::string> generic_atomic_name(Declaration* called, std::string_view name) {
		const std::string_view generic = name.substr(0, name.find('['));
		static constexpr std::string_view generics[] = {
			"atomic_load", "atomic_store", "interlocked_and", "interlocked_or", "interlocked_xor", "interlocked_exchange",
			"interlocked_exchange_add", "interlocked_increment", "interlocked_decrement", "interlocked_compare_exchange",
			"interlocked_compare_exchange_weak",
		};
		if (generic.size() == name.size() || std::find(std::begin(generics), std::end(generics), generic) == std::end(generics)
			|| called->generic_values.size() < 2 || ConstantValue::Kind::ENUM_MEMBER != called->generic_values[1].kind) {
			return std::nullopt;
		}
		std::string ordering = called->generic_values[1].member;
		std::transform(ordering.begin(), ordering.end(), ordering.begin(), [](char c) { return static_cast<char>(std::tolower(c)); });
		const bool weak = generic.ends_with("_weak");
		const std::string_view operation = weak ? generic.substr(0, generic.size() - 5) : generic;
		return std::format("{}_T{}_{}", operation, weak ? "_weak" : "", ordering);
	}

	/*
	 * How a generic compare-exchange's instance is ordered when it fails: its failure_order, the third compile-time
	 * parameter, a LoadOrder member. Nothing for an instance without one.
	 */
	static std::optional<LLVM::AtomicOrdering> generic_failure_ordering(Declaration* called) {
		if (called->generic_values.size() < 3 || ConstantValue::Kind::ENUM_MEMBER != called->generic_values[2].kind) {
			return std::nullopt;
		}
		const std::string& member = called->generic_values[2].member;
		return member == "ACQUIRE" ? LLVM::AtomicOrdering::acquire
			: member == "NO_FENCE" ? LLVM::AtomicOrdering::monotonic
			: LLVM::AtomicOrdering::seq_cst;
	}

	/*
	 * Whether the function being generated has its atomics, fences and spin hints call the model checker's hooks
	 * (TargetOptions.model_checked, docs/testing.md's Model Checking): with the option, every function's but base's,
	 * whose atomics are the runtime's own machinery (its allocator, morestack, and the hooks themselves), which a hook
	 * switching fibers in the middle of would break; never in compile-time code.
	 */
	static bool model_checks(Generator& generator) {
		if (generator.options == nullptr || !generator.options->model_checked || generator.compile_time || generator.state == nullptr) {
			return false;
		}
		Declaration* current = generator.state->declaration;
		if (current == nullptr || current->package_path == nullptr) {
			return true;
		}
		// base's own atomics are the runtime's machinery, the allocator's and morestack's among them, not the test's
		return !is_base_package(current->package_path);
	}

	// A memory order as base/runtime's ModelOrder numbers it: relaxed, acquire, release, acquire-release, sequentially consistent.
	static int64_t model_order(LLVM::AtomicOrdering ordering) {
		switch (ordering) {
			case LLVM::AtomicOrdering::monotonic: return 0;
			case LLVM::AtomicOrdering::acquire: return 1;
			case LLVM::AtomicOrdering::release: return 2;
			case LLVM::AtomicOrdering::acq_rel: return 3;
			case LLVM::AtomicOrdering::not_atomic:
			case LLVM::AtomicOrdering::unordered:
			case LLVM::AtomicOrdering::seq_cst:
				return 4;
		}
	}

	/*
	 * An atomic operation as a call to runtime.model_atomic (base/runtime/model.hsc), which does it, or has the model
	 * checker do it: its operation, order and width, its address, and its operands as words, zero-extended; what it
	 * gives back, the old value and whether a compare-exchange succeeded, is turned back into the intrinsic's results.
	 * Operations on more than 8 bytes aren't modelled, and are emitted as they are (false).
	 */
	static bool emit_model_atomic(Generator& generator, std::string_view name, TypeInfoFunction const* function,
		const std::vector<mlir::Value>& arguments, Emitted& result, std::optional<LLVM::AtomicOrdering> failure = std::nullopt) {

		Declaration* hook = base_declaration_named(generator, "runtime", "model_atomic");
		if (hook == nullptr) {
			return false;
		}
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		const int64_t order = model_order(ordering_suffix(name));
		// How a compare-exchange is ordered when it fails, as emit_atomic orders it; the others' is their own
		const int64_t failure_order = model_order(failure.value_or(failure_ordering(ordering_suffix(name))));
		bool weak = false;
		if (name.ends_with("_weak")) {
			name.remove_suffix(5);
			weak = true;
		}
		TypeInfo const* target = static_cast<TypeInfoPointer const*>(base(function->input[0].type))->base_type;
		TypeInfo const* value_type = target != nullptr ? target : BUILTIN_rawptr;
		if (value_type->size > 8) {
			return false;
		}
		// base/runtime's ModelOperation
		int64_t operation = -1;
		const std::pair<std::string_view, int64_t> operations[] = {
			{ "atomic_load_", 0 }, { "atomic_store_", 1 }, { "interlocked_exchange_add_", 3 }, { "interlocked_exchange_", 2 },
			{ "interlocked_and_", 5 }, { "interlocked_or_", 6 }, { "interlocked_xor_", 7 }, { "interlocked_increment_", 3 },
			{ "interlocked_decrement_", 4 }, { "interlocked_compare_exchange_", 8 },
		};
		for (const auto& [prefix, code] : operations) {
			if (name.starts_with(prefix)) {
				operation = code;
				break;
			}
		}
		if (operation < 0) {
			return false;
		}
		if (operation == 8 && weak) {
			operation = 9;
		}
		mlir::Type word = integer_type(generator, 8);
		mlir::Type value_llvm = llvm_type(generator, value_type);
		const bool pointer = value_llvm == pointer_type(generator);
		auto to_word = [&](mlir::Value given) -> mlir::Value {
			if (pointer) {
				return LLVM::PtrToIntOp::create(b, l, word, given);
			}
			return value_type->size < 8 ? static_cast<mlir::Value>(LLVM::ZExtOp::create(b, l, word, given)) : given;
		};
		mlir::Value operand = constant_int(generator, word, 0);
		mlir::Value expected = constant_int(generator, word, 0);
		if (operation == 8 || operation == 9) {
			operand = to_word(arguments[1]);
			expected = to_word(arguments[2]);
		}
		else if (name.starts_with("interlocked_increment_") || name.starts_with("interlocked_decrement_")) {
			operand = constant_int(generator, word, 1);
		}
		else if (operation != 0) {
			operand = to_word(arguments[1]);
		}
		mlir::Type small = integer_type(generator, 4);
		LLVM::LLVMFuncOp called = function_for(generator, hook);
		auto call = LLVM::CallOp::create(b, l, called, mlir::ValueRange{ constant_int(generator, small, operation), constant_int(generator, small, order),
			constant_int(generator, small, static_cast<int64_t>(value_type->size)), arguments[0], operand, expected,
			constant_int(generator, small, failure_order) });
		call.setCConv(called.getCConv());
		mlir::Value answer = call.getResult();
		mlir::Value old_word = extract(generator, answer, 0);
		mlir::Value old = old_word;
		if (pointer) {
			old = LLVM::IntToPtrOp::create(b, l, value_llvm, old_word);
		}
		else if (value_type->size < 8) {
			old = LLVM::TruncOp::create(b, l, value_llvm, old_word);
		}
		if (operation == 1) {
			return true;
		}
		TypeInfo* result_type = function->output.empty() ? nullptr : function->output[0].type;
		if (operation == 8 || operation == 9) {
			// (old, success), as a compare-exchange's own results are
			mlir::Type pair = LLVM::LLVMStructType::getLiteral(generator.context, { value_llvm, mlir::IntegerType::get(generator.context, 1) });
			mlir::Value made = LLVM::UndefOp::create(b, l, pair);
			made = insert(generator, made, old, { 0 });
			made = insert(generator, made, extract(generator, answer, 1), { 1 });
			result = value(made, nullptr);
			result.kind = ValueKind::RESULTS;
			result.results = { function->output[0].type, function->output[1].type };
			return true;
		}
		result = value(old, result_type);
		return true;
	}

	/*
	 * A fence or spin hint as a call to a model hook (base/runtime/model.hsc), named and given what it needs: a fence its
	 * order, a spin hint nothing. False if the runtime hasn't the hook, when it's emitted as it is.
	 */
	static bool emit_model_call(Generator& generator, std::string_view hook_name, std::optional<int64_t> order) {
		Declaration* hook = base_declaration_named(generator, "runtime", hook_name);
		if (hook == nullptr) {
			return false;
		}
		LLVM::LLVMFuncOp called = function_for(generator, hook);
		std::vector<mlir::Value> arguments;
		if (order) {
			arguments.push_back(constant_int(generator, integer_type(generator, 4), *order));
		}
		auto call = LLVM::CallOp::create(generator.builder, generator.loc, called, arguments);
		call.setCConv(called.getCConv());
		return true;
	}

	/*
	 * An intrinsic's instructions (base/intrinsics): trap, memory, volatile and atomic accesses,
	 * fences, the carrier register, and the platform's own instructions.
	 */
	static Emitted emit_compile_time_service(Generator& generator, std::string_view name, TypeInfoFunction const* function,
		const std::vector<mlir::Value>& arguments, const ast::Node* where);
	static Emitted emit_compiler_call(Generator& generator, std::string_view name, TypeInfoFunction const* function,
		const std::vector<mlir::Value>& arguments, const ast::Node* where);

	// ---------------------------------------------------------------------------------------------
	// Fibers (docs/calling_convention.md, Suspending and Resuming a Fiber)

	constexpr std::string_view FIBER_START_SYMBOL = "hemera.fiber_start";
	constexpr std::string_view FIBER_RESUME_SYMBOL = "hemera.fiber_resume";
	constexpr std::string_view FIBER_SUSPEND_SYMBOL = "hemera.fiber_suspend";

	// Where the fiber switches find what they read: offsets into Fiber and CarrierBlock.
	struct FiberOffsets {
		// The fiber's: where fiber_suspend left its state, on its own stack
		size_t saved_sp = 0;
		// The carrier's: the resume loop's state, for the fiber running on it
		size_t resume_frame = 0;
		size_t resume_return = 0;
		size_t resume_parent = 0;
		size_t carrier_limit = 0;
		size_t carrier_segment = 0;
		size_t current_fiber = 0;
		size_t scheduler_sp = 0;
		size_t shadow_stack_base = 0;
		// Fiber.state: where, how many bytes, and the values for .Running and .Suspended
		size_t state = 0;
		size_t state_size = 0;
		uint64_t running = 0;
		uint64_t suspended = 0;
	};

	static bool runtime_integer(Generator& generator, std::string_view name, uint64_t& value) {
		Declaration* declaration = base_declaration_named(generator, "runtime", name);
		ast::Node* literal = declaration != nullptr && declaration->node != nullptr ? definition_value(declaration->node) : nullptr;
		if (literal == nullptr || ast::NodeType::LITERAL != literal->node_type || TokenType::LITERAL_INTEGER != literal->value.type) {
			return false;
		}
		value = parse_integer(text_of(literal->value.value));
		return true;
	}

	static bool runtime_offset(Generator& generator, std::string_view type_name, std::string_view member, size_t& offset) {
		Declaration* declaration = base_declaration_named(generator, "runtime", type_name);
		if (declaration == nullptr || declaration->type_value == nullptr || !is_variant(declaration->type_value, TypeInfoVariant::STRUCT)) {
			return false;
		}
		TypeInfo* type = nullptr;
		std::vector<int64_t> path;
		return find_member(generator, static_cast<TypeInfoStruct const*>(base(declaration->type_value)), intern(std::string(member)),
			offset, type, path);
	}

	static bool fiber_offsets(Generator& generator, FiberOffsets& offsets) {
		size_t resume = 0;
		bool found = runtime_offset(generator, "Fiber", "resume", resume)
			&& runtime_offset(generator, "FiberResumeState", "saved_sp", offsets.saved_sp);
		offsets.saved_sp += resume;
		const std::pair<std::string_view, size_t*> carrier_fields[] = {
			{ "stack_limit", &offsets.carrier_limit }, { "stack_segment", &offsets.carrier_segment },
			{ "current_fiber", &offsets.current_fiber }, { "scheduler_sp", &offsets.scheduler_sp },
			{ "shadow_stack_base", &offsets.shadow_stack_base }, { "resume_frame", &offsets.resume_frame },
			{ "resume_return", &offsets.resume_return }, { "resume_parent", &offsets.resume_parent },
		};
		for (const auto& [name, offset] : carrier_fields) {
			found = found && runtime_offset(generator, "CarrierBlock", name, *offset);
		}
		// The state, which the switches keep up to date
		Declaration* fiber = base_declaration_named(generator, "runtime", "Fiber");
		if (!found || fiber == nullptr || fiber->type_value == nullptr) {
			return false;
		}
		TypeInfo* state_type = nullptr;
		std::vector<int64_t> path;
		if (!find_member(generator, static_cast<TypeInfoStruct const*>(base(fiber->type_value)), intern(std::string("state")), offsets.state,
			state_type, path) || !is_variant(state_type, TypeInfoVariant::ENUM)) {
			return false;
		}
		offsets.state_size = state_type->size;
		offsets.running = static_cast<uint64_t>(enum_value(state_type, intern(std::string("Running"))));
		offsets.suspended = static_cast<uint64_t>(enum_value(state_type, intern(std::string("Suspended"))));
		return offsets.state_size == 1 || offsets.state_size == 2 || offsets.state_size == 4 || offsets.state_size == 8;
	}

	// Storing a fiber's state, as wide as FiberState is.
	static std::string set_state(const FiberOffsets& o, uint64_t value) {
		const char suffix = o.state_size == 1 ? 'b' : o.state_size == 2 ? 'w' : o.state_size == 4 ? 'l' : 'q';
		return std::format("\tmov{} ${}, {}(%rdi)\n", suffix, value, o.state);
	}

	/*
	 * Where fiber_suspend leaves a fiber's state on its own stack, from saved_sp: MXCSR and the x87
	 * control word (with SSE), then the innermost frame's base pointer, the carrier's stack_limit and
	 * stack_segment, rbx, r12, r13 and r15, and the return address into that frame, where it continues.
	 */
	struct SuspendedLayout {
		size_t top_frame = 0;
		size_t limit = 0;
		size_t segment = 0;
		size_t registers = 0;
		size_t continuation = 0;
	};

	/*
	 * On AArch64: the top frame's x29, the limit and segment, x19 to x27, then fiber_suspend's x30, and
	 * with fp, FPCR and d8 to d15 after it, so the offsets are the same either way.
	 */
	constexpr size_t AARCH64_SUSPENDED_SIZE = 112;
	constexpr size_t AARCH64_SUSPENDED_FP_SIZE = 176;
	/*
	 * On RISC-V: the top frame's s0, the limit and segment, s1 to s10, then fiber_suspend's ra, and with fp, fcsr and
	 * fs0 to fs11 after it, at 112 to 208: 216 bytes, made 224 to keep the stack 16-byte aligned.
	 */
	constexpr size_t RISCV64_SUSPENDED_SIZE = 112;
	constexpr size_t RISCV64_SUSPENDED_FP_SIZE = 224;

	static SuspendedLayout suspended_layout(bool sse, bool aarch64 = false, bool riscv64 = false) {
		if (aarch64) {
			return SuspendedLayout{ 0, 8, 16, 24, 96 };
		}
		if (riscv64) {
			return SuspendedLayout{ 0, 8, 16, 24, 104 };
		}
		const size_t floating = sse ? 16 : 0;
		return SuspendedLayout{ floating, floating + 8, floating + 16, floating + 24, floating + 56 };
	}

	/*
	 * fiber_start, fiber_resume, fiber_suspend, fiber_entry and the resume loop, for x86-64 frames
	 * that chain through rbp. run is runtime.fiber_run's symbol. With SSE, MXCSR and the x87 control
	 * word are callee-saved too; without it, as in a kernel, those instructions may not be allowed.
	 *
	 * Switching away from the scheduler pushes its callee-saved registers and the carrier's
	 * stack_limit, stack_segment and current_fiber on its own stack, and switching back pops them.
	 * A suspended fiber's state is on its own stack (suspended_layout), and the Fiber only keeps where.
	 * The resume loop keeps its state in rcx, rsi, rdi, r9, r10 and r11, which no function returns
	 * anything in, so a re-entered frame's result reaches its caller untouched, and the frame it
	 * re-entered last in the carrier block, since the fiber only runs on one carrier at a time.
	 */
	static std::string fiber_assembly(const FiberOffsets& o, std::string_view run, bool sse, bool cfi) {
		const std::string_view pad = landing_pad(cfi, false);
		const SuspendedLayout layout = suspended_layout(sse);
		const std::string save_floating = sse ? "\tsubq $16, %rsp\n\tstmxcsr (%rsp)\n\tfnstcw 4(%rsp)\n" : "";
		const std::string restore_floating = sse ? "\tldmxcsr (%rsp)\n\tfldcw 4(%rsp)\n\taddq $16, %rsp\n" : "";
		// The scheduler's state, on its own stack: 8 pushes and padding after the return address keep rsp 16-byte aligned
		std::string save_scheduler = "\tpushq %rbx\n\tpushq %rbp\n\tpushq %r12\n\tpushq %r13\n\tpushq %r15\n";
		save_scheduler += std::format("\tpushq {}(%r14)\n\tpushq {}(%r14)\n\tpushq {}(%r14)\n\tsubq $8, %rsp\n",
			o.carrier_limit, o.carrier_segment, o.current_fiber);
		save_scheduler += save_floating;
		save_scheduler += std::format("\tmovq %rsp, {}(%r14)\n", o.scheduler_sp);
		/*
		 * The shadow stack pointer, 0 without shadow stacks, where rdsspq does nothing. It and incsspq are
		 * written as bytes, since the assembler only takes them for targets with shadow stacks.
		 */
		save_scheduler += std::format("\txorl %eax, %eax\n\t.byte 0xf3, 0x48, 0x0f, 0x1e, 0xc8\n\tmovq %rax, {}(%r14)\n", o.shadow_stack_base);
		auto back_to_scheduler = [&](int exit) {
			// Drop the fiber's entries from the shadow stack, at most 255 at a time; none without shadow stacks
			std::string text = "\txorl %ecx, %ecx\n\t.byte 0xf3, 0x48, 0x0f, 0x1e, 0xc9\n\ttestq %rcx, %rcx\n\tjz 3f\n";
			text += std::format("\tmovq {}(%r14), %rax\n\tsubq %rcx, %rax\n\tshrq $3, %rax\n", o.shadow_stack_base);
			text += "2:\n\ttestq %rax, %rax\n\tjz 3f\n\tmovq %rax, %rcx\n\tcmpq $255, %rcx\n\tjbe 4f\n\tmovl $255, %ecx\n";
			text += "4:\n\t.byte 0xf3, 0x48, 0x0f, 0xae, 0xe9\n\tsubq %rcx, %rax\n\tjmp 2b\n3:\n";
			text += std::format("\tmovq {}(%r14), %rsp\n", o.scheduler_sp);
			text += restore_floating;
			text += std::format("\taddq $8, %rsp\n\tpopq {}(%r14)\n\tpopq {}(%r14)\n\tpopq {}(%r14)\n",
				o.current_fiber, o.carrier_segment, o.carrier_limit);
			text += "\tpopq %r15\n\tpopq %r13\n\tpopq %r12\n\tpopq %rbp\n\tpopq %rbx\n";
			text += std::format("\tmovl ${}, %eax\n\tretq\n", exit);
			return text;
		};
		std::string text = "\t.text\n";
		// fiber_start(fiber, stack top, stack limit): onto the fiber's first segment, into fiber_entry
		text += std::format("\t.p2align 4\n{}:\n{}", assembly_name(FIBER_START_SYMBOL), pad);
		text += save_scheduler;
		text += std::format("\tmovq %rdi, {}(%r14)\n\tmovq %rdx, {}(%r14)\n\tmovq $0, {}(%r14)\n\tmovq $0, {}(%r14)\n",
			o.current_fiber, o.carrier_limit, o.carrier_segment, o.resume_frame);
		text += set_state(o, o.running);
		text += "\tmovq %rsi, %rsp\n\txorl %ebp, %ebp\n\tcallq hemera.fiber_entry\n\tud2\n";
		// fiber_entry: the fiber's bottom frame, calling runtime.fiber_run(fiber); after that, it's finished
		text += "\t.p2align 4\nhemera.fiber_entry:\n\tpushq %rbp\n\tmovq %rsp, %rbp\n";
		// Where the resume loop re-enters this frame, with an indirect jump
		text += std::format("\tcallq {}\n{}", assembly_name(run), pad);
		text += back_to_scheduler(1);
		// fiber_resume(fiber): the carrier's segment and limit back from the fiber's stack, then re-enter its frames, innermost first
		text += std::format("\t.p2align 4\n{}:\n{}", assembly_name(FIBER_RESUME_SYMBOL), pad);
		text += save_scheduler;
		text += std::format("\tmovq %rdi, {}(%r14)\n", o.current_fiber);
		text += set_state(o, o.running);
		text += std::format("\tmovq {}(%rdi), %rax\n", o.saved_sp);
		text += std::format("\tmovq {}(%rax), %r9\n\tmovq %r9, {}(%r14)\n", layout.segment, o.carrier_segment);
		text += std::format("\tmovq {}(%rax), %r9\n\tmovq %r9, {}(%r14)\n", layout.limit, o.carrier_limit);
		text += std::format("\tmovq {}(%rax), %r10\n\tmovq {}(%rax), %r11\n\tmovl $1, %esi\n", layout.top_frame, layout.continuation);
		text += "hemera.fiber_reenter_next:\n";
		text += std::format("\tmovq %r10, {}(%r14)\n", o.resume_frame);
		// r9 for what's copied, since rcx holds the frame bottom the loop is going to re-enter at
		text += std::format("\tmovq 8(%r10), %r9\n\tmovq %r9, {}(%r14)\n", o.resume_return);
		text += std::format("\tmovq (%r10), %r9\n\tmovq %r9, {}(%r14)\n", o.resume_parent);
		text += "\tleaq 16(%r10), %rsp\n\tcallq hemera.fiber_reenter\n";
		// The frame returned, to here: on to its caller, whose frame bottom the stack pointer is at now
		text += std::format("{}:\n\tmovq %rsp, %rcx\n", assembly_name(FIBER_LOOP_RETURN_SYMBOL));
		text += std::format("\tmovq {}(%r14), %r11\n\tmovq {}(%r14), %r10\n", o.resume_return, o.resume_parent);
		text += "\txorl %esi, %esi\n\tjmp hemera.fiber_reenter_next\n";
		// fiber_reenter: only reached by the call above, which put the loop's address in the frame's return slot
		text += "\t.p2align 4\nhemera.fiber_reenter:\n\tmovq %r10, %rbp\n\ttestl %esi, %esi\n\tjz 1f\n";
		text += std::format("\tmovq {}(%rdi), %rsp\n", o.saved_sp);
		text += restore_floating;
		// Past the frame pointer, limit and segment, to the registers, and past the return address after them
		text += std::format("\taddq ${}, %rsp\n", layout.registers - layout.top_frame);
		text += "\tpopq %r15\n\tpopq %r13\n\tpopq %r12\n\tpopq %rbx\n\taddq $8, %rsp\n\tjmpq *%r11\n";
		text += "1:\n\tmovq %rcx, %rsp\n\tjmpq *%r11\n";
		// fiber_suspend(fiber): its state on its own stack, where it is, and back to the scheduler
		text += std::format("\t.p2align 4\n{}:\n{}", assembly_name(FIBER_SUSPEND_SYMBOL), pad);
		text += "\tpushq %rbx\n\tpushq %r12\n\tpushq %r13\n\tpushq %r15\n";
		text += std::format("\tpushq {}(%r14)\n\tpushq {}(%r14)\n\tpushq %rbp\n", o.carrier_segment, o.carrier_limit);
		text += save_floating;
		text += std::format("\tmovq %rsp, {}(%rdi)\n", o.saved_sp);
		// Suspended frames hold their real return addresses
		text += std::format("\tmovq {}(%r14), %rax\n\ttestq %rax, %rax\n\tjz 1f\n", o.resume_frame);
		text += std::format("\tmovq {}(%r14), %rcx\n\tmovq %rcx, 8(%rax)\n\tmovq $0, {}(%r14)\n", o.resume_return, o.resume_frame);
		text += "1:\n";
		text += set_state(o, o.suspended);
		text += back_to_scheduler(0);
		return text;
	}

	// Storing a fiber's state on AArch64, the fiber in x0.
	static std::string set_state_aarch64(const FiberOffsets& o, uint64_t value) {
		const char* store = o.state_size == 1 ? "strb w9" : o.state_size == 2 ? "strh w9" : o.state_size == 4 ? "str w9" : "str x9";
		return aarch64_move("x9", value) + std::format("\t{}, [x0, #{}]\n", store, o.state);
	}

	/*
	 * The fiber switches and the resume loop on AArch64 (docs/calling_convention.md, AArch64), as on
	 * x86-64. The scheduler's state on its own stack, from scheduler_sp: x19 to x27, x29, x30, the
	 * carrier's stack_limit, stack_segment and current_fiber, and with fp, FPCR and d8 to d15. A
	 * suspended fiber's is suspended_layout's. Nothing is pushed by a call here, so the loop leaves the
	 * stack pointer where it is: at the fiber's saved state the first time, and then at the bottom of
	 * the frame that returned, below everything live. fiber_reenter puts the loop's address in the
	 * frame record, which functions return through, and the loop keeps its state in x9 to x12, which
	 * no function returns anything in.
	 *
	 * With control-flow integrity (docs/calling_convention.md, Resuming): each frame's return address is signed
	 * with the stack pointer at its entry, which is its frame pointer plus 16, as every Hemera frame keeps its frame
	 * record at the top (LLVM's "frame-record-at-top"). So fiber_reenter signs the loop's address that way, and the
	 * loop authenticates each continuation against the frame that just returned before branching to it. Those use
	 * PACIA1716 and AUTIA1716, in x17 with the modifier in x16, which are hints, so they do nothing without pointer
	 * authentication, as PACIASP doesn't. And where the thread has a Guarded Control Stack (CHKFEAT, also a hint, says
	 * so), its pointer when the scheduler switches in is kept in shadow_stack_base, and the fiber's entries above it
	 * are popped when it switches out, as INCSSP does on x86-64.
	 */
	static std::string fiber_assembly_aarch64(const FiberOffsets& o, std::string_view run, bool fp, bool cfi) {
		const SuspendedLayout layout = suspended_layout(fp, true);
		const size_t scheduler_size = fp ? 192 : 112;
		const size_t suspended_size = fp ? AARCH64_SUSPENDED_FP_SIZE : AARCH64_SUSPENDED_SIZE;
		// FPCR and d8 to d15 at offset, from sp
		auto floating = [&](size_t offset, bool save) {
			if (!fp) {
				return std::string();
			}
			std::string text = save ? std::format("\tmrs x9, fpcr\n\tstr x9, [sp, #{}]\n", offset)
				: std::format("\tldr x9, [sp, #{}]\n\tmsr fpcr, x9\n", offset);
			for (int i = 8; i < 16; i += 2) {
				text += std::format("\t{} d{}, d{}, [sp, #{}]\n", save ? "stp" : "ldp", i, i + 1, offset + 8 + static_cast<size_t>(i - 8) * 8);
			}
			return text;
		};
		std::string save_scheduler = std::format("\tsub sp, sp, #{}\n", scheduler_size);
		save_scheduler += "\tstp x19, x20, [sp]\n\tstp x21, x22, [sp, #16]\n\tstp x23, x24, [sp, #32]\n\tstp x25, x26, [sp, #48]\n";
		save_scheduler += std::format("\tstp x27, x29, [sp, #64]\n\tldr x9, [x28, #{}]\n\tstp x30, x9, [sp, #80]\n", o.carrier_limit);
		save_scheduler += std::format("\tldr x9, [x28, #{}]\n\tldr x10, [x28, #{}]\n\tstp x9, x10, [sp, #96]\n", o.carrier_segment, o.current_fiber);
		save_scheduler += floating(112, true);
		save_scheduler += std::format("\tmov x9, sp\n\tstr x9, [x28, #{}]\n", o.scheduler_sp);
		if (cfi) {
			// CHKFEAT X16 clears bit 0 where the thread has a GCS; its pointer, GCSPR_EL0, then
			save_scheduler += "\tmov x16, #1\n\thint #40\n\tmov x9, xzr\n\ttbnz x16, #0, 20f\n\tmrs x9, s3_3_c2_c5_1\n20:\n";
			save_scheduler += std::format("\tstr x9, [x28, #{}]\n", o.shadow_stack_base);
		}
		else {
			save_scheduler += std::format("\tstr xzr, [x28, #{}]\n", o.shadow_stack_base);
		}
		auto back_to_scheduler = [&](int exit) {
			std::string text;
			if (cfi) {
				// The fiber's GCS entries popped (GCSPOPM), down to where the scheduler's are
				text += std::format("\tldr x9, [x28, #{}]\n\tcbz x9, 22f\n21:\n\tmrs x10, s3_3_c2_c5_1\n\tcmp x10, x9\n\tb.hs 22f\n",
					o.shadow_stack_base);
				text += "\tsysl x10, #3, c7, c7, #1\n\tb 21b\n22:\n";
			}
			text += std::format("\tldr x9, [x28, #{}]\n\tmov sp, x9\n", o.scheduler_sp);
			text += floating(112, false);
			text += std::format("\tldp x9, x10, [sp, #96]\n\tstr x9, [x28, #{}]\n\tstr x10, [x28, #{}]\n", o.carrier_segment, o.current_fiber);
			text += std::format("\tldp x30, x9, [sp, #80]\n\tstr x9, [x28, #{}]\n", o.carrier_limit);
			text += "\tldp x19, x20, [sp]\n\tldp x21, x22, [sp, #16]\n\tldp x23, x24, [sp, #32]\n\tldp x25, x26, [sp, #48]\n";
			text += std::format("\tldp x27, x29, [sp, #64]\n\tadd sp, sp, #{}\n\tmov w0, #{}\n\tret\n", scheduler_size, exit);
			return text;
		};
		std::string text = "\t.text\n";
		// fiber_start(fiber, stack top, stack limit): onto the fiber's first segment, into fiber_entry
		text += std::format("\t.p2align 4\n{}:\n{}", assembly_name(FIBER_START_SYMBOL), landing_pad(cfi, true));
		text += save_scheduler;
		text += std::format("\tstr x0, [x28, #{}]\n\tstr x2, [x28, #{}]\n\tstr xzr, [x28, #{}]\n\tstr xzr, [x28, #{}]\n",
			o.current_fiber, o.carrier_limit, o.carrier_segment, o.resume_frame);
		text += set_state_aarch64(o, o.running);
		text += "\tmov sp, x1\n\tmov x29, xzr\n\tbl hemera.fiber_entry\n\tbrk #1\n";
		// fiber_entry: the fiber's bottom frame, calling runtime.fiber_run(fiber); after that, it's finished
		text += std::format("\t.p2align 4\nhemera.fiber_entry:\n{}\tstp x29, x30, [sp, #-16]!\n\tmov x29, sp\n",
			cfi ? "\tpaciasp\n" : "");
		// Where the resume loop re-enters this frame, with an indirect branch
		text += std::format("\tbl {}\n{}", assembly_name(run), landing_pad(cfi, true, false));
		text += back_to_scheduler(1);
		// fiber_resume(fiber): the carrier's segment and limit back from the fiber's stack, then re-enter its frames, innermost first
		text += std::format("\t.p2align 4\n{}:\n{}", assembly_name(FIBER_RESUME_SYMBOL), landing_pad(cfi, true));
		text += save_scheduler;
		text += std::format("\tstr x0, [x28, #{}]\n", o.current_fiber);
		text += set_state_aarch64(o, o.running);
		text += std::format("\tldr x9, [x0, #{}]\n\tmov sp, x9\n", o.saved_sp);
		text += std::format("\tldr x10, [sp, #{}]\n\tstr x10, [x28, #{}]\n", layout.segment, o.carrier_segment);
		text += std::format("\tldr x10, [sp, #{}]\n\tstr x10, [x28, #{}]\n", layout.limit, o.carrier_limit);
		text += std::format("\tldr x10, [sp, #{}]\n\tldr x11, [sp, #{}]\n\tmov w12, #1\n", layout.top_frame, layout.continuation);
		text += "hemera.fiber_reenter_next:\n";
		text += std::format("\tstr x10, [x28, #{}]\n", o.resume_frame);
		text += std::format("\tldr x9, [x10, #8]\n\tstr x9, [x28, #{}]\n", o.resume_return);
		text += std::format("\tldr x9, [x10]\n\tstr x9, [x28, #{}]\n", o.resume_parent);
		text += "\tbl hemera.fiber_reenter\n";
		// The frame returned, to here: on to its caller, whose frame bottom the stack pointer is at now
		text += std::format("{}:\n", assembly_name(FIBER_LOOP_RETURN_SYMBOL));
		if (cfi) {
			// The continuation, signed with the stack pointer at the returned frame's entry: its frame pointer plus 16
			text += std::format("\tldr x17, [x28, #{}]\n\tldr x16, [x28, #{}]\n\tadd x16, x16, #16\n\thint #12\n\tmov x11, x17\n",
				o.resume_return, o.resume_frame);
			text += std::format("\tldr x10, [x28, #{}]\n", o.resume_parent);
		}
		else {
			text += std::format("\tldr x11, [x28, #{}]\n\tldr x10, [x28, #{}]\n", o.resume_return, o.resume_parent);
		}
		text += "\tmov w12, wzr\n\tb hemera.fiber_reenter_next\n";
		// fiber_reenter: only reached by the bl above, whose return address the frame returns through now
		if (cfi) {
			// The loop's address signed as the frame's prologue signed what it replaces: with its frame pointer plus 16
			text += "\t.p2align 4\nhemera.fiber_reenter:\n\tmov x17, x30\n\tadd x16, x10, #16\n\thint #8\n\tstr x17, [x10, #8]\n";
			text += "\tmov x29, x10\n\tcbz w12, 1f\n";
		}
		else {
			text += "\t.p2align 4\nhemera.fiber_reenter:\n\tstr x30, [x10, #8]\n\tmov x29, x10\n\tcbz w12, 1f\n";
		}
		text += "\tldp x19, x20, [sp, #24]\n\tldp x21, x22, [sp, #40]\n\tldp x23, x24, [sp, #56]\n\tldp x25, x26, [sp, #72]\n";
		text += "\tldr x27, [sp, #88]\n";
		text += floating(104, false);
		text += std::format("\tadd sp, sp, #{}\n", suspended_size);
		text += "1:\n\tbr x11\n";
		// fiber_suspend(fiber): its state on its own stack, where it is, and back to the scheduler
		text += std::format("\t.p2align 4\n{}:\n{}", assembly_name(FIBER_SUSPEND_SYMBOL), landing_pad(cfi, true));
		text += std::format("\tsub sp, sp, #{}\n", suspended_size);
		text += std::format("\tldr x9, [x28, #{}]\n\tldr x10, [x28, #{}]\n\tstr x29, [sp]\n\tstp x9, x10, [sp, #8]\n",
			o.carrier_limit, o.carrier_segment);
		text += "\tstp x19, x20, [sp, #24]\n\tstp x21, x22, [sp, #40]\n\tstp x23, x24, [sp, #56]\n\tstp x25, x26, [sp, #72]\n";
		text += "\tstp x27, x30, [sp, #88]\n";
		text += floating(104, true);
		text += std::format("\tmov x9, sp\n\tstr x9, [x0, #{}]\n", o.saved_sp);
		// Suspended frames hold their real return addresses
		text += std::format("\tldr x9, [x28, #{}]\n\tcbz x9, 1f\n", o.resume_frame);
		text += std::format("\tldr x10, [x28, #{}]\n\tstr x10, [x9, #8]\n\tstr xzr, [x28, #{}]\n", o.resume_return, o.resume_frame);
		text += "1:\n";
		text += set_state_aarch64(o, o.suspended);
		text += back_to_scheduler(0);
		return text;
	}

	// Storing a fiber's state on RISC-V, the fiber in a0.
	static std::string set_state_riscv64(const FiberOffsets& o, uint64_t value) {
		const char* store = o.state_size == 1 ? "sb" : o.state_size == 2 ? "sh" : o.state_size == 4 ? "sw" : "sd";
		return std::format("\tli t6, {}\n\t{} t6, {}(a0)\n", value, store, o.state);
	}

	/*
	 * The fiber switches and the resume loop on RISC-V, as on AArch64, with RISC-V's frame record: a frame's s0 is the
	 * stack pointer at its entry, its return address at s0 - 8 and its caller's s0 at s0 - 16. The scheduler's state on
	 * its own stack, from scheduler_sp: s1 to s10, s0, ra, the carrier's stack_limit, stack_segment and current_fiber,
	 * and with fp, fcsr and fs0 to fs11. A suspended fiber's is suspended_layout's. The loop keeps its state in t3 to t6,
	 * which no function returns anything in, leaving t2, Zicfilp's label, alone; after a frame returns, the stack
	 * pointer is at its s0, below everything its caller has live.
	 *
	 * With control-flow integrity: landing pads at the switches' entries, and at fiber_entry's continuation, which the
	 * loop re-enters; and Zicfiss's shadow stack, which, as AArch64's GCS, a call doesn't push onto but each frame's
	 * prologue does (sspush ra) and its epilogue pops and checks (sspopchk ra). So fiber_reenter pushes the loop's
	 * return, which the frame returns through, the switches keep ssp as the scheduler switches to a fiber in
	 * shadow_stack_base, ssrdp's 0 where the thread has no shadow stack, and put it back when they switch back,
	 * dropping the fiber's entries. fiber_start and fiber_resume push their own return first, which the switch back
	 * checks before returning to the scheduler, as a function's prologue and epilogue would.
	 */
	static std::string fiber_assembly_riscv64(const FiberOffsets& o, std::string_view run, bool fp, bool cfi, bool branch_to_pop) {
		const SuspendedLayout layout = suspended_layout(fp, false, true);
		const size_t scheduler_size = fp ? 240 : 128;
		const size_t suspended_size = fp ? RISCV64_SUSPENDED_FP_SIZE : RISCV64_SUSPENDED_SIZE;
		// fcsr and fs0 to fs11 at offset, from sp
		auto floating = [&](size_t offset, bool save) {
			if (!fp) {
				return std::string();
			}
			std::string text = save ? std::format("\tfrcsr t6\n\tsd t6, {}(sp)\n", offset)
				: std::format("\tld t6, {}(sp)\n\tfscsr t6\n", offset);
			for (size_t i = 0; i < 12; ++i) {
				text += std::format("\t{} fs{}, {}(sp)\n", save ? "fsd" : "fld", i, offset + 8 + i * 8);
			}
			return text;
		};
		// s1 to s10 from offset, from sp
		auto saved = [&](size_t offset, bool save) {
			std::string text;
			for (size_t i = 1; i <= 10; ++i) {
				text += std::format("\t{} s{}, {}(sp)\n", save ? "sd" : "ld", i, offset + (i - 1) * 8);
			}
			return text;
		};
		std::string save_scheduler = std::format("\taddi sp, sp, -{}\n", scheduler_size);
		save_scheduler += saved(0, true);
		save_scheduler += std::format("\tsd s0, 80(sp)\n\tsd ra, 88(sp)\n\tld t6, {}(s11)\n\tsd t6, 96(sp)\n", o.carrier_limit);
		save_scheduler += std::format("\tld t6, {}(s11)\n\tsd t6, 104(sp)\n\tld t6, {}(s11)\n\tsd t6, 112(sp)\n",
			o.carrier_segment, o.current_fiber);
		save_scheduler += floating(128, true);
		save_scheduler += std::format("\tsd sp, {}(s11)\n", o.scheduler_sp);
		save_scheduler += cfi ? riscv64_shadow_stack("ssrdp t6") + std::format("\tsd t6, {}(s11)\n", o.shadow_stack_base)
			: std::format("\tsd zero, {}(s11)\n", o.shadow_stack_base);
		auto back_to_scheduler = [&](int exit) {
			// The fiber's entries off the shadow stack, ssp back where it was as the scheduler switched to it
			std::string text = cfi ? std::format("\tld t6, {}(s11)\n\tbeqz t6, 7f\n\tcsrw 0x11, t6\n7:\n", o.shadow_stack_base)
				: std::string();
			text += std::format("\tld sp, {}(s11)\n", o.scheduler_sp);
			text += floating(128, false);
			text += std::format("\tld t6, 104(sp)\n\tsd t6, {}(s11)\n\tld t6, 112(sp)\n\tsd t6, {}(s11)\n", o.carrier_segment, o.current_fiber);
			text += std::format("\tld t6, 96(sp)\n\tsd t6, {}(s11)\n\tld ra, 88(sp)\n\tld s0, 80(sp)\n", o.carrier_limit);
			text += saved(0, false);
			text += std::format("\taddi sp, sp, {}\n\tli a0, {}\n", scheduler_size, exit);
			if (cfi) {
				text += riscv64_shadow_pop(branch_to_pop);
			}
			text += "\tret\n";
			return text;
		};
		// A switch's own return, onto the shadow stack before ssrdp takes its base
		const std::string push_return = cfi ? riscv64_shadow_stack("sspush ra") : std::string();
		std::string text = "\t.text\n" + riscv64_extensions_open(fp, false);
		// fiber_start(fiber, stack top, stack limit): onto the fiber's first segment, into fiber_entry
		text += std::format("\t.p2align 2\n{}:\n{}", assembly_name(FIBER_START_SYMBOL), riscv64_landing_pad(cfi));
		text += push_return;
		text += save_scheduler;
		text += std::format("\tsd a0, {}(s11)\n\tsd a2, {}(s11)\n\tsd zero, {}(s11)\n\tsd zero, {}(s11)\n",
			o.current_fiber, o.carrier_limit, o.carrier_segment, o.resume_frame);
		text += set_state_riscv64(o, o.running);
		text += "\tmv sp, a1\n\tli s0, 0\n\tcall hemera.fiber_entry\n\tebreak\n";
		// fiber_entry: the fiber's bottom frame, calling runtime.fiber_run(fiber); after that, it's finished
		text += "\t.p2align 2\nhemera.fiber_entry:\n\taddi sp, sp, -16\n\tsd ra, 8(sp)\n\tsd s0, 0(sp)\n\taddi s0, sp, 16\n";
		// Where the resume loop re-enters this frame, with an indirect jump
		text += riscv64_call_landing(cfi, std::format("call {}", assembly_name(run)));
		text += back_to_scheduler(1);
		// fiber_resume(fiber): the carrier's segment and limit back from the fiber's stack, then re-enter its frames, innermost first
		text += std::format("\t.p2align 2\n{}:\n{}", assembly_name(FIBER_RESUME_SYMBOL), riscv64_landing_pad(cfi));
		text += push_return;
		text += save_scheduler;
		text += std::format("\tsd a0, {}(s11)\n", o.current_fiber);
		text += set_state_riscv64(o, o.running);
		text += std::format("\tld sp, {}(a0)\n", o.saved_sp);
		text += std::format("\tld t6, {}(sp)\n\tsd t6, {}(s11)\n", layout.segment, o.carrier_segment);
		text += std::format("\tld t6, {}(sp)\n\tsd t6, {}(s11)\n", layout.limit, o.carrier_limit);
		text += std::format("\tld t3, {}(sp)\n\tld t4, {}(sp)\n\tli t5, 1\n", layout.top_frame, layout.continuation);
		text += "hemera.fiber_reenter_next:\n";
		text += std::format("\tsd t3, {}(s11)\n", o.resume_frame);
		text += std::format("\tld t6, -8(t3)\n\tsd t6, {}(s11)\n", o.resume_return);
		text += std::format("\tld t6, -16(t3)\n\tsd t6, {}(s11)\n", o.resume_parent);
		text += "\tcall hemera.fiber_reenter\n";
		// The frame returned, to here: on to its caller, whose frame bottom the stack pointer is at now
		text += std::format("{}:\n", assembly_name(FIBER_LOOP_RETURN_SYMBOL));
		text += std::format("\tld t4, {}(s11)\n\tld t3, {}(s11)\n", o.resume_return, o.resume_parent);
		text += "\tli t5, 0\n\tj hemera.fiber_reenter_next\n";
		// fiber_reenter: only reached by the call above, whose return address the frame returns through now
		text += "\t.p2align 2\nhemera.fiber_reenter:\n\tsd ra, -8(t3)\n\tmv s0, t3\n\tbeqz t5, 1f\n";
		text += saved(layout.registers, false);
		text += floating(layout.continuation + 8, false);
		text += std::format("\taddi sp, sp, {}\n", suspended_size);
		text += "1:\n";
		// The loop's return onto the shadow stack, which the frame's epilogue checks its return against
		if (cfi) {
			text += riscv64_shadow_stack("sspush ra");
		}
		text += "\tjr t4\n";
		// fiber_suspend(fiber): its state on its own stack, where it is, and back to the scheduler
		text += std::format("\t.p2align 2\n{}:\n{}", assembly_name(FIBER_SUSPEND_SYMBOL), riscv64_landing_pad(cfi));
		text += std::format("\taddi sp, sp, -{}\n", suspended_size);
		text += std::format("\tld t6, {}(s11)\n\tld t5, {}(s11)\n\tsd s0, {}(sp)\n\tsd t6, {}(sp)\n\tsd t5, {}(sp)\n",
			o.carrier_limit, o.carrier_segment, layout.top_frame, layout.limit, layout.segment);
		text += saved(layout.registers, true);
		text += std::format("\tsd ra, {}(sp)\n", layout.continuation);
		text += floating(layout.continuation + 8, true);
		text += std::format("\tsd sp, {}(a0)\n", o.saved_sp);
		// Suspended frames hold their real return addresses
		text += std::format("\tld t6, {}(s11)\n\tbeqz t6, 1f\n", o.resume_frame);
		text += std::format("\tld t5, {}(s11)\n\tsd t5, -8(t6)\n\tsd zero, {}(s11)\n", o.resume_return, o.resume_frame);
		text += "1:\n";
		text += set_state_riscv64(o, o.suspended);
		text += back_to_scheduler(0);
		return text + riscv64_extensions_close(fp);
	}

	/*
	 * What lower_to_llvm's stack walks need to follow fibers (define_stack_walker): the resume loop's
	 * return address, and FIBER_WALK_SYMBOL: the offsets of the carrier's resume_return and of a
	 * fiber's saved_sp, state (and its size, and .Suspended), and of the top frame's base pointer and
	 * continuation from saved_sp (suspended_layout).
	 */
	static void fiber_walk_table(Generator& generator, const FiberOffsets& o, bool sse) {
		assembly_function(generator, FIBER_LOOP_RETURN_SYMBOL, no_arguments(generator));
		const SuspendedLayout layout = suspended_layout(sse, ArchType::aarch64 == generator.options->architecture,
			ArchType::riscv64 == generator.options->architecture);
		const std::vector<int64_t> values{ static_cast<int64_t>(o.resume_return), static_cast<int64_t>(o.saved_sp),
			static_cast<int64_t>(o.state), static_cast<int64_t>(o.state_size), static_cast<int64_t>(o.suspended),
			static_cast<int64_t>(layout.top_frame), static_cast<int64_t>(layout.continuation) };
		mlir::Type i64 = integer_type(generator, 8);
		mlir::Type type = LLVM::LLVMArrayType::get(i64, values.size());
		auto tensor = mlir::RankedTensorType::get({ static_cast<int64_t>(values.size()) }, i64);
		mlir::OpBuilder::InsertionGuard guard(generator.builder);
		generator.builder.setInsertionPointToEnd(generator.module.getBody());
		LLVM::GlobalOp::create(generator.builder, generator.loc, type, true, LLVM::Linkage::Internal, FIBER_WALK_SYMBOL,
			mlir::DenseElementsAttr::get(tensor, llvm::ArrayRef<int64_t>(values)), 8);
	}

	/*
	 * intrinsics.fiber_start, fiber_resume and fiber_suspend: calls to the generated switches, made
	 * once. For now on x86-64.
	 */
	static bool emit_fiber_intrinsic(Generator& generator, std::string_view name, TypeInfoFunction const* function,
		const std::vector<mlir::Value>& arguments, const ast::Node* where, Emitted& result) {

		if (name != "fiber_start" && name != "fiber_resume" && name != "fiber_suspend") {
			return false;
		}
		if (ArchType::x86_64 != generator.options->architecture && ArchType::aarch64 != generator.options->architecture
			&& ArchType::riscv64 != generator.options->architecture) {
			unsupported(generator, where, "fibers are only made for x86-64, AArch64 and RISC-V so far (docs/multitasking.md, Open Questions)");
			result = intrinsic_value(zero_of(generator, llvm_type(generator, function->output.empty() ? BUILTIN_int : function->output[0].type)),
				function);
			return true;
		}
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		if (!generator.module.lookupSymbol<LLVM::LLVMFuncOp>(FIBER_START_SYMBOL)) {
			FiberOffsets offsets;
			Declaration* run = base_declaration_named(generator, "runtime", "fiber_run");
			if (!fiber_offsets(generator, offsets) || run == nullptr) {
				unsupported(generator, where, "base/runtime's fibers aren't what the compiler expects");
				return true;
			}
			// Only the assembly calls it, which LLVM doesn't count as a use, so it's kept by being external
			LLVM::LLVMFuncOp run_function = function_for(generator, run);
			run_function.setLinkage(LLVM::Linkage::External);
			const std::string run_symbol = run_function.getSymName().str();
			if (ArchType::riscv64 == generator.options->architecture) {
				const std::string features = target_features(*generator.options);
				const bool fp = !feature_turned_off(features, "d") && !feature_turned_off(features, "f");
				generator.module_assembly.push_back(fiber_assembly_riscv64(offsets, run_symbol, fp,
					control_flow_integrity(*generator.options), feature_turned_on(features, "branch-to-sspopchk")));
				fiber_walk_table(generator, offsets, fp);
			}
			else if (ArchType::aarch64 == generator.options->architecture) {
				const bool fp = generator.options->cpu_features.find("-fp-armv8") == std::string::npos;
				generator.module_assembly.push_back(fiber_assembly_aarch64(offsets, run_symbol, fp, control_flow_integrity(*generator.options)));
				fiber_walk_table(generator, offsets, fp);
			}
			else {
				const bool sse = generator.options->cpu_features.find("-sse") == std::string::npos;
				generator.module_assembly.push_back(fiber_assembly(offsets, run_symbol, sse, control_flow_integrity(*generator.options)));
				fiber_walk_table(generator, offsets, sse);
			}
		}
		mlir::Type pointer = pointer_type(generator);
		mlir::Type i32 = integer_type(generator, 4);
		// Declared with the assembly, which is how it's made only once whichever of these comes first
		assembly_function(generator, std::string(FIBER_START_SYMBOL), LLVM::LLVMFunctionType::get(i32, { pointer, pointer, pointer }));
		if (name == "fiber_suspend") {
			LLVM::LLVMFuncOp suspend = assembly_function(generator, std::string(FIBER_SUSPEND_SYMBOL),
				LLVM::LLVMFunctionType::get(LLVM::LLVMVoidType::get(generator.context), { pointer }));
			LLVM::CallOp::create(b, l, suspend, mlir::ValueRange{ arguments[0] });
			result = Emitted{};
			return true;
		}
		LLVM::CallOp call;
		if (name == "fiber_start") {
			// The first segment is the rest of the fiber's block, with its limit STACK_GUARD above the Fiber
			Declaration* block_size = base_declaration_named(generator, "runtime", "FIBER_BLOCK_SIZE");
			Declaration* guard = base_declaration_named(generator, "runtime", "STACK_GUARD");
			Declaration* fiber = base_declaration_named(generator, "runtime", "Fiber");
			if (block_size == nullptr || guard == nullptr || fiber == nullptr || fiber->type_value == nullptr) {
				unsupported(generator, where, "base/runtime's fibers aren't what the compiler expects");
				return true;
			}
			mlir::Value top_offset = emit_constant_value(generator, block_size, BUILTIN_usize, where);
			mlir::Value guard_offset = emit_constant_value(generator, guard, BUILTIN_usize, where);
			mlir::Value limit_offset = LLVM::AddOp::create(b, l, guard_offset,
				constant_int(generator, usize_type(generator), static_cast<int64_t>(fiber->type_value->size)));
			mlir::Type i8 = integer_type(generator, 1);
			mlir::Value top = LLVM::GEPOp::create(b, l, pointer, i8, arguments[0], llvm::SmallVector<LLVM::GEPArg>{ top_offset });
			mlir::Value limit = LLVM::GEPOp::create(b, l, pointer, i8, arguments[0], llvm::SmallVector<LLVM::GEPArg>{ limit_offset });
			LLVM::LLVMFuncOp start = assembly_function(generator, std::string(FIBER_START_SYMBOL),
				LLVM::LLVMFunctionType::get(i32, { pointer, pointer, pointer }));
			call = LLVM::CallOp::create(b, l, start, mlir::ValueRange{ arguments[0], top, limit });
		}
		else {
			LLVM::LLVMFuncOp resume = assembly_function(generator, std::string(FIBER_RESUME_SYMBOL),
				LLVM::LLVMFunctionType::get(i32, { pointer }));
			call = LLVM::CallOp::create(b, l, resume, mlir::ValueRange{ arguments[0] });
		}
		// What it returns: FiberExit's .Yielded (0) or .Finished (1)
		TypeInfo* exit = function->output.empty() ? nullptr : function->output[0].type;
		result = intrinsic_value(exit != nullptr ? convert(generator, call.getResult(), BUILTIN_u32, exit) : call.getResult(), function);
		return true;
	}

	static mlir::Value shift_amount(Generator& generator, mlir::Value amount, mlir::Type target);

	// A vector of bools as LLVM's i1 lanes, which select and the reductions take.
	static mlir::Value mask_bits(Generator& generator, mlir::Value mask) {
		return LLVM::ICmpOp::create(generator.builder, generator.loc, LLVM::ICmpPredicate::ne, mask,
			constant_int(generator, mask.getType(), 0));
	}

	// An amount for every bit of value: one per lane for a vector, as wide as what it shifts.
	static mlir::Value amount_for(Generator& generator, mlir::Value amount, mlir::Type target) {
		if (auto vector = llvm::dyn_cast<mlir::VectorType>(target)) {
			return splat(generator, shift_amount(generator, amount, vector.getElementType()), target);
		}
		return shift_amount(generator, amount, target);
	}

	// A constant argument's value, which the checker made sure is one, like rotate_lanes' count.
	static int64_t constant_argument(mlir::Value argument) {
		if (auto constant = argument.getDefiningOp<LLVM::ConstantOp>()) {
			if (auto integer = llvm::dyn_cast<mlir::IntegerAttr>(constant.getValue())) {
				return integer.getInt();
			}
		}
		return 0;
	}

	// base/intrinsics' vector and bit functions (docs/types.md, Vectors), by name.
	static bool emit_vector_intrinsic(Generator& generator, std::string_view name, TypeInfoFunction const* function,
		const std::vector<mlir::Value>& arguments, Emitted& result) {

		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		TypeInfo* result_type = function->output.empty() ? nullptr : function->output[0].type;
		if (name == "splat") {
			result = value(splat(generator, arguments[0], llvm_type(generator, result_type)), result_type);
			return true;
		}
		if (name == "select" && is_variant(result_type, TypeInfoVariant::VECTOR)) {
			result = value(LLVM::SelectOp::create(b, l, mask_bits(generator, arguments[0]), arguments[1], arguments[2]), result_type);
			return true;
		}
		/*
		 * An integer's or bool's choice without a branch (docs/memory.md, Secrets): a mask of all ones or
		 * all zeros from the condition, passed through an empty assembly block so the optimizer can't see
		 * that it's one or the other, and turn it back into a branch; then (chosen & mask) | (otherwise & ~mask)
		 */
		if (name == "select") {
			mlir::Type type = arguments[1].getType();
			const unsigned bits = std::max(type.getIntOrFloatBitWidth(), 8u);
			mlir::Type wide = b.getIntegerType(bits);
			auto widen = [&](mlir::Value v) {
				return v.getType() == wide ? v : static_cast<mlir::Value>(LLVM::ZExtOp::create(b, l, wide, v));
			};
			mlir::Value mask = LLVM::SubOp::create(b, l, constant_int(generator, wide, 0), widen(arguments[0]));
			mask = assembly(generator, wide, { mask }, "", "=r,0");
			mlir::Value chosen = LLVM::AndOp::create(b, l, widen(arguments[1]), mask);
			mlir::Value otherwise = LLVM::AndOp::create(b, l, widen(arguments[2]),
				LLVM::XOrOp::create(b, l, mask, constant_signed(generator, wide, -1)));
			mlir::Value both = LLVM::OrOp::create(b, l, chosen, otherwise);
			result = value(wide == type ? both : static_cast<mlir::Value>(LLVM::TruncOp::create(b, l, type, both)), result_type);
			return true;
		}
		// compiler.declassify and compiler.secret only change what the checker knows
		if (name == "declassify" || name == "secret") {
			/*
			 * With --valgrind-secrets, through memory Memcheck is told is undefined or defined again, so it
			 * reports what depends on a secret (docs/memory.md, Checking the Machine Code)
			 */
			if (generator.options != nullptr && generator.options->valgrind_secrets && !generator.compile_time
				&& ArchType::x86_64 == generator.options->architecture && in_function(generator) && result_type->size > 0) {

				mlir::Value slot = make_raw_slot(generator, arguments[0].getType(), std::max<size_t>(result_type->alignment, 1));
				LLVM::StoreOp::create(b, l, arguments[0], slot);
				valgrind_request(generator, name == "secret" ? MEMCHECK_MAKE_MEM_UNDEFINED : MEMCHECK_MAKE_MEM_DEFINED, slot,
					result_type->size);
				result = value(LLVM::LoadOp::create(b, l, arguments[0].getType(), slot), result_type);
				return true;
			}
			result = value(arguments[0], result_type);
			return true;
		}
		if (name == "rotate_lanes") {
			const int64_t count = static_cast<int64_t>(static_cast<TypeInfoVector const*>(base(result_type))->count);
			const int64_t by = constant_argument(arguments[1]);
			llvm::SmallVector<int32_t> mask;
			for (int64_t i = 0; i < count; ++i) {
				mask.push_back(static_cast<int32_t>((i + by) % count));
			}
			result = value(LLVM::ShuffleVectorOp::create(b, l, arguments[0], arguments[0], mask), result_type);
			return true;
		}
		if (name == "reduce_add" || name == "reduce_and" || name == "reduce_or" || name == "reduce_xor") {
			mlir::Type lane = llvm_type(generator, result_type);
			mlir::Value reduced = name == "reduce_add" ? static_cast<mlir::Value>(LLVM::vector_reduce_add::create(b, l, lane, arguments[0]))
				: name == "reduce_and" ? static_cast<mlir::Value>(LLVM::vector_reduce_and::create(b, l, lane, arguments[0]))
				: name == "reduce_or" ? static_cast<mlir::Value>(LLVM::vector_reduce_or::create(b, l, lane, arguments[0]))
				: static_cast<mlir::Value>(LLVM::vector_reduce_xor::create(b, l, lane, arguments[0]));
			result = value(reduced, result_type);
			return true;
		}
		if (name == "any_true" || name == "all_true") {
			mlir::Value bits = mask_bits(generator, arguments[0]);
			mlir::Type one = b.getI1Type();
			mlir::Value reduced = name == "any_true" ? static_cast<mlir::Value>(LLVM::vector_reduce_or::create(b, l, one, bits))
				: static_cast<mlir::Value>(LLVM::vector_reduce_and::create(b, l, one, bits));
			result = value(reduced, result_type);
			return true;
		}
		if (name == "rotate_left" || name == "rotate_right") {
			mlir::Value amount = amount_for(generator, arguments[1], arguments[0].getType());
			mlir::Value rotated = name == "rotate_left" ? static_cast<mlir::Value>(LLVM::FshlOp::create(b, l, arguments[0], arguments[0], amount))
				: static_cast<mlir::Value>(LLVM::FshrOp::create(b, l, arguments[0], arguments[0], amount));
			result = value(rotated, result_type);
			return true;
		}
		if (name == "byte_swap") {
			result = value(LLVM::ByteSwapOp::create(b, l, arguments[0]), result_type);
			return true;
		}
		// Defined for 0 too, as the width in bits
		if (name == "leading_zeros") {
			result = value(LLVM::CountLeadingZerosOp::create(b, l, arguments[0].getType(), arguments[0], false), result_type);
			return true;
		}
		if (name == "trailing_zeros") {
			result = value(LLVM::CountTrailingZerosOp::create(b, l, arguments[0].getType(), arguments[0], false), result_type);
			return true;
		}
		if (name == "count_ones") {
			result = value(LLVM::CtPopOp::create(b, l, arguments[0].getType(), arguments[0]), result_type);
			return true;
		}
		// LLVM's *.with.overflow, signed or not as the type is, its overflow bit alone: the sum's the plain operator's
		if (name == "add_overflows" || name == "subtract_overflows" || name == "multiply_overflows") {
			const bool is_signed_type = !function->input.empty() && is_signed(function->input[0].type);
			mlir::Type pair = LLVM::LLVMStructType::getLiteral(b.getContext(), { arguments[0].getType(), b.getI1Type() });
			mlir::Value checked;
			if (name == "add_overflows") {
				checked = is_signed_type ? static_cast<mlir::Value>(LLVM::SAddWithOverflowOp::create(b, l, pair, arguments[0], arguments[1]))
					: static_cast<mlir::Value>(LLVM::UAddWithOverflowOp::create(b, l, pair, arguments[0], arguments[1]));
			}
			else if (name == "subtract_overflows") {
				checked = is_signed_type ? static_cast<mlir::Value>(LLVM::SSubWithOverflowOp::create(b, l, pair, arguments[0], arguments[1]))
					: static_cast<mlir::Value>(LLVM::USubWithOverflowOp::create(b, l, pair, arguments[0], arguments[1]));
			}
			else {
				checked = is_signed_type ? static_cast<mlir::Value>(LLVM::SMulWithOverflowOp::create(b, l, pair, arguments[0], arguments[1]))
					: static_cast<mlir::Value>(LLVM::UMulWithOverflowOp::create(b, l, pair, arguments[0], arguments[1]));
			}
			result = value(LLVM::ExtractValueOp::create(b, l, checked, 1), result_type);
			return true;
		}
		return false;
	}

	/*
	 * Whether an x86 target has an extension, like sse4.1 or fma, by LLVM's name for it, from its CPU and features as
	 * the code generator works them out; the host's for compile-time code, which runs there. Other targets are taken to
	 * have what the float functions need: AArch64's floats always round and fuse.
	 */
	static bool x86_has(Generator& generator, std::string_view feature) {
		const ArchType architecture = generator.options != nullptr ? generator.options->architecture : ArchType::x86_64;
		if (ArchType::x86_64 != architecture && ArchType::x86 != architecture && !generator.compile_time) {
			return true;
		}
		if (auto found = generator.x86_features.find(feature); found != generator.x86_features.end()) {
			return found->second;
		}
		bool has = false;
		if (generator.compile_time || generator.options == nullptr) {
			has = llvm::sys::getHostCPUFeatures().lookup(feature);
		}
		else {
			static std::once_flag registered;
			std::call_once(registered, [] {
				llvm::InitializeAllTargetInfos();
				llvm::InitializeAllTargets();
				llvm::InitializeAllTargetMCs();
			});
			const llvm::Triple triple(ArchType::x86 == architecture ? "i686-unknown-unknown" : "x86_64-unknown-unknown");
			std::string error;
			const llvm::Target* target = llvm::TargetRegistry::lookupTarget(triple, error);
			const std::string cpu = generator.options->cpu.empty() ? "generic" : generator.options->cpu;
			std::unique_ptr<llvm::MCSubtargetInfo> info(target != nullptr
				? target->createMCSubtargetInfo(triple, cpu, target_features(*generator.options)) : nullptr);
			has = info != nullptr && info->checkFeatures("+" + std::string(feature));
		}
		generator.x86_features.emplace(std::string(feature), has);
		return has;
	}

	// A float constant of type, a float or a vector of them, in every lane.
	static mlir::Value float_constant(Generator& generator, mlir::Type type, double number) {
		auto vector = llvm::dyn_cast<mlir::VectorType>(type);
		mlir::Type lane = vector ? vector.getElementType() : type;
		mlir::Value scalar = LLVM::ConstantOp::create(generator.builder, generator.loc, lane,
			generator.builder.getFloatAttr(lane, number));
		return vector ? splat(generator, scalar, type) : scalar;
	}

	/*
	 * floor, ceil, trunc or round_even of x, a float or a vector of them, without the instructions that round: for a
	 * magnitude under 2^p, p the fraction's bits, adding 2^p and taking it away again rounds it to a whole number, to
	 * even as the default rounding does, and that's moved a step for the others. Bigger magnitudes, infinities and NaNs
	 * are whole or have no whole number, and are given back as they are; zero keeps its sign.
	 */
	static mlir::Value rounded_by_adding(Generator& generator, std::string_view name, mlir::Value x) {
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		mlir::Type type = x.getType();
		auto vector = llvm::dyn_cast<mlir::VectorType>(type);
		const unsigned bits = (vector ? vector.getElementType() : type).getIntOrFloatBitWidth();
		mlir::Value big = float_constant(generator, type, 32 == bits ? 0x1p23 : 0x1p52);
		mlir::Value one = float_constant(generator, type, 1);
		mlir::Value magnitude = LLVM::FAbsOp::create(b, l, x);
		mlir::Value even = LLVM::CopySignOp::create(b, l, LLVM::FSubOp::create(b, l, LLVM::FAddOp::create(b, l, magnitude, big), big), x);
		mlir::Value rounded = even;
		if (name == "floor") {
			rounded = LLVM::SelectOp::create(b, l, LLVM::FCmpOp::create(b, l, LLVM::FCmpPredicate::ogt, even, x),
				LLVM::FSubOp::create(b, l, even, one), even);
		}
		else if (name == "ceil") {
			rounded = LLVM::SelectOp::create(b, l, LLVM::FCmpOp::create(b, l, LLVM::FCmpPredicate::olt, even, x),
				LLVM::FAddOp::create(b, l, even, one), even);
		}
		else if (name == "trunc") {
			mlir::Value past = LLVM::FCmpOp::create(b, l, LLVM::FCmpPredicate::ogt, LLVM::FAbsOp::create(b, l, even), magnitude);
			rounded = LLVM::SelectOp::create(b, l, past, LLVM::FSubOp::create(b, l, even, LLVM::CopySignOp::create(b, l, one, x)), even);
		}
		rounded = LLVM::CopySignOp::create(b, l, rounded, x);
		mlir::Value small = LLVM::FCmpOp::create(b, l, LLVM::FCmpPredicate::olt, magnitude, big);
		return LLVM::SelectOp::create(b, l, small, rounded, x);
	}

	/*
	 * base/intrinsics' float functions (docs/types.md, Floats), on a float or each lane of a vector of them: LLVM's
	 * intrinsics, which become instructions, where the target has them; rounding by adding (rounded_by_adding) without
	 * SSE4.1, and runtime.fused_multiply_add_f32 and _f64, lane by lane, without FMA. Never a call to libm's functions,
	 * which nothing Hemera builds links.
	 */
	static bool emit_float_intrinsic(Generator& generator, std::string_view name, TypeInfoFunction const* function,
		const std::vector<mlir::Value>& arguments, Emitted& result) {

		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		TypeInfo* result_type = function->output.empty() ? nullptr : function->output[0].type;
		mlir::Value made;
		if (name == "square_root" && arguments.size() == 1) {
			made = LLVM::SqrtOp::create(b, l, arguments[0]);
		}
		else if (name == "copy_sign" && arguments.size() == 2) {
			made = LLVM::CopySignOp::create(b, l, arguments[0], arguments[1]);
		}
		else if (name == "to_integer_unchecked" && arguments.size() == 1 && result_type != nullptr) {
			// The plain conversion, for a number the code's proved within range: a cast saturates instead
			TypeInfo const* whole = base(result_type);
			TypeInfo const* lane = TypeInfoVariant::VECTOR == whole->variant
				? static_cast<TypeInfoVector const*>(whole)->element_type : result_type;
			const mlir::Type target = llvm_type(generator, result_type);
			made = is_wide_integer(target) ? saturated_to_integer(generator, target, arguments[0], is_signed(lane))
				: is_signed(lane) ? static_cast<mlir::Value>(LLVM::FPToSIOp::create(b, l, target, arguments[0]))
				: static_cast<mlir::Value>(LLVM::FPToUIOp::create(b, l, target, arguments[0]));
		}
		else if (name == "minimum" && arguments.size() == 2) {
			made = LLVM::MinimumOp::create(b, l, arguments[0], arguments[1]);
		}
		else if (name == "maximum" && arguments.size() == 2) {
			made = LLVM::MaximumOp::create(b, l, arguments[0], arguments[1]);
		}
		else if ((name == "floor" || name == "ceil" || name == "trunc" || name == "round_even") && arguments.size() == 1) {
			if (!x86_has(generator, "sse4.1")) {
				made = rounded_by_adding(generator, name, arguments[0]);
			}
			else if (name == "floor") {
				made = LLVM::FFloorOp::create(b, l, arguments[0]);
			}
			else if (name == "ceil") {
				made = LLVM::FCeilOp::create(b, l, arguments[0]);
			}
			else if (name == "trunc") {
				made = LLVM::FTruncOp::create(b, l, arguments[0]);
			}
			else {
				made = LLVM::RoundEvenOp::create(b, l, arguments[0]);
			}
		}
		else if (name == "fused_multiply_add" && arguments.size() == 3) {
			if (x86_has(generator, "fma")) {
				made = LLVM::FMAOp::create(b, l, arguments[0], arguments[1], arguments[2]);
			}
			else {
				mlir::Type type = arguments[0].getType();
				auto vector = llvm::dyn_cast<mlir::VectorType>(type);
				mlir::Type lane = vector ? vector.getElementType() : type;
				Declaration* software = base_declaration_named(generator, "runtime",
					lane.getIntOrFloatBitWidth() == 32 ? "fused_multiply_add_f32" : "fused_multiply_add_f64");
				if (software == nullptr) {
					return false;
				}
				LLVM::LLVMFuncOp called = function_for(generator, software);
				auto fused = [&](mlir::Value x, mlir::Value y, mlir::Value z) {
					auto call = LLVM::CallOp::create(b, l, called, mlir::ValueRange{ x, y, z });
					call.setCConv(called.getCConv());
					return call.getResult();
				};
				if (!vector) {
					made = fused(arguments[0], arguments[1], arguments[2]);
				}
				else {
					made = LLVM::PoisonOp::create(b, l, type);
					for (int64_t i = 0; i < vector.getNumElements(); ++i) {
						mlir::Value index = LLVM::ConstantOp::create(b, l, b.getI32Type(), static_cast<int32_t>(i));
						auto lane_of = [&](mlir::Value v) {
							return static_cast<mlir::Value>(LLVM::ExtractElementOp::create(b, l, v, index));
						};
						made = LLVM::InsertElementOp::create(b, l, made, fused(lane_of(arguments[0]), lane_of(arguments[1]),
							lane_of(arguments[2])), index);
					}
				}
			}
		}
		else {
			return false;
		}
		result = value(made, result_type);
		return true;
	}

	static Emitted emit_intrinsic(Generator& generator, Declaration* called, TypeInfoFunction const* function,
		const std::vector<mlir::Value>& arguments, const ast::Node* where) {

		const std::string full_name = text_of(called->name);
		std::string_view name = full_name;
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		TypeInfo* result_type = function->output.empty() ? nullptr : function->output[0].type;
		Emitted result;
		if (name == "trap") {
			LLVM::Trap::create(b, l);
			return never_returning();
		}
		if (name == "stack_pointer") {
			return value(LLVM::StackSaveOp::create(b, l, pointer_type(generator)), result_type);
		}
		/*
		 * llvm.expect, which LowerExpectIntrinsic turns into branch weights (2000 to 1) on the branch the condition
		 * decides, then drops: without them LLVM guesses, and takes x != 0 to be true 5 times in 8. It runs before
		 * inlining, so the hint only counts where it's written, never through a function that returns it.
		 */
		if ((name == "expect" && arguments.size() == 2) || ((name == "likely" || name == "unlikely") && arguments.size() == 1)) {
			const mlir::Value expected = name == "expect" ? arguments[1] : boolean(generator, name == "likely");
			return value(LLVM::ExpectOp::create(b, l, arguments[0], expected), result_type);
		}
		// The vector and bit functions are matched by their generic's name, splat for splat[Words]
		if (Emitted vector_result; emit_vector_intrinsic(generator, name.substr(0, name.find('[')), function, arguments, vector_result)) {
			return vector_result;
		}
		if (Emitted float_result; emit_float_intrinsic(generator, name.substr(0, name.find('[')), function, arguments, float_result)) {
			return float_result;
		}
		if (name == "spin_hint" && model_checks(generator) && emit_model_call(generator, "model_spin", std::nullopt)) {
			return result;
		}
		if (name == "spin_hint") {
			const ArchType architecture = generator.options != nullptr ? generator.options->architecture : ArchType::x86_64;
			if (ArchType::x86_64 == architecture || ArchType::x86 == architecture) {
				assembly(generator, mlir::Type(), {}, "pause", "~{memory}");
			}
			else if (ArchType::aarch64 == architecture) {
				assembly(generator, mlir::Type(), {}, "yield", "~{memory}");
			}
			return result;
		}
		if (name == "mem_copy") {
			LLVM::MemmoveOp::create(b, l, arguments[0], arguments[1], arguments[2], false);
			return result;
		}
		if (name == "mem_copy_non_overlapping") {
			LLVM::MemcpyOp::create(b, l, arguments[0], arguments[1], arguments[2], false);
			return result;
		}
		// What a T starts with, where it is, rather than copied there, so a relative pointer in it stays in place
		if (name.substr(0, name.find('[')) == "store_defaults" && arguments.size() == 1 && function->input.size() == 1) {
			TypeInfo const* pointer = base(function->input[0].type);
			if (pointer != nullptr && TypeInfoVariant::POINTER == pointer->variant) {
				store_defaults(generator, static_cast<TypeInfoPointer const*>(pointer)->base_type, arguments[0]);
			}
			return result;
		}
		if (name == "mem_zero") {
			LLVM::MemsetOp::create(b, l, arguments[0], constant_int(generator, integer_type(generator, 1), 0), arguments[1], false);
			return result;
		}
		// Volatile, so the zeros are written even when nothing reads them after (docs/memory.md, Secrets)
		if (name == "secure_zero") {
			LLVM::MemsetOp::create(b, l, arguments[0], constant_int(generator, integer_type(generator, 1), 0), arguments[1], true);
			return result;
		}
		/*
		 * Where the program's image starts, for addresses relative to it: __ImageBase, which lld-link
		 * defines, for PE/COFF; __ehdr_start for ELF, weak, since a linker script may leave the
		 * headers out of memory; and a macOS program's Mach-O header, __mh_execute_header, which ld64
		 * defines. Null where there's none.
		 */
		if (name == "image_base") {
			const bool coff = ObjectFormatType::COFF == generator.options->object_format;
			const bool elf = ObjectFormatType::ELF == generator.options->object_format;
			const bool mach_o = ObjectFormatType::MachO == generator.options->object_format && hosted_mac(generator)
				&& !generator.options->typed_library;
			if (generator.compile_time || (!coff && !elf && !mach_o)) {
				return value(zero_of(generator, pointer_type(generator)), result_type);
			}
			// A UEFI image made from an ELF starts a page below the ELF's headers, where its linking defines __ImageBase
			// Mach-O's underscore is added to "_mh_execute_header" as to every other name
			const char* symbol = coff || OSType::UEFI == generator.options->os ? "__ImageBase"
				: mach_o ? "_mh_execute_header" : "__ehdr_start";
			LLVM::GlobalOp base = generator.module.lookupSymbol<LLVM::GlobalOp>(symbol);
			if (!base) {
				mlir::OpBuilder::InsertionGuard guard(generator.builder);
				generator.builder.setInsertionPointToEnd(generator.module.getBody());
				base = LLVM::GlobalOp::create(generator.builder, generator.loc, integer_type(generator, 1), true,
					coff || mach_o ? LLVM::Linkage::External : LLVM::Linkage::ExternWeak, symbol, mlir::Attribute());
			}
			return value(LLVM::AddressOfOp::create(b, l, base), result_type);
		}
		/*
		 * The table of functions' starts and names, for stack traces: filled in once every function
		 * is generated (generate_function_names), and empty without debug info
		 */
		// The program's import table, filled in once every function is generated (generate_library_imports)
		if (name == "library_imports") {
			if (generator.compile_time || result_type == nullptr) {
				return value(zero_of(generator, llvm_type(generator, result_type)), result_type);
			}
			if (!generator.library_imports) {
				mlir::OpBuilder::InsertionGuard guard(generator.builder);
				generator.builder.setInsertionPointToEnd(generator.module.getBody());
				generator.library_imports = LLVM::GlobalOp::create(generator.builder, generator.loc, llvm_type(generator, result_type),
					true, LLVM::Linkage::Internal, "hemera.library_imports", mlir::Attribute(), 8);
				generator.library_imports_type = result_type;
			}
			return value(load(generator, result_type, LLVM::AddressOfOp::create(b, l, generator.library_imports)), result_type);
		}
		/*
		 * The coverage counters, and the constants the program compares with: empty views the back end fills in when it
		 * instruments the program (instrument_coverage)
		 */
		if (name == "coverage_counters" || name == "coverage_constants") {
			if (generator.compile_time || result_type == nullptr) {
				return value(zero_of(generator, llvm_type(generator, result_type)), result_type);
			}
			const char* symbol = name == "coverage_counters" ? COVERAGE_SYMBOL : COVERAGE_CONSTANTS_SYMBOL;
			const mlir::Type view_type = llvm_type(generator, result_type);
			LLVM::GlobalOp counters = generator.module.lookupSymbol<LLVM::GlobalOp>(symbol);
			if (!counters) {
				mlir::OpBuilder::InsertionGuard guard(generator.builder);
				generator.builder.setInsertionPointToEnd(generator.module.getBody());
				counters = LLVM::GlobalOp::create(generator.builder, generator.loc, view_type, false, LLVM::Linkage::Internal,
					symbol, mlir::Attribute(), 8);
				generator.builder.setInsertionPointToStart(generator.builder.createBlock(&counters.getInitializerRegion()));
				LLVM::ReturnOp::create(generator.builder, generator.loc, zero_of(generator, view_type));
			}
			return value(load(generator, result_type, LLVM::AddressOfOp::create(b, l, counters)), result_type);
		}
		if (name == "function_names") {
			if (generator.compile_time || result_type == nullptr) {
				return value(zero_of(generator, llvm_type(generator, result_type)), result_type);
			}
			if (!generator.function_names) {
				mlir::OpBuilder::InsertionGuard guard(generator.builder);
				generator.builder.setInsertionPointToEnd(generator.module.getBody());
				generator.function_names = LLVM::GlobalOp::create(generator.builder, generator.loc, llvm_type(generator, result_type),
					true, LLVM::Linkage::Internal, "hemera.function_names", mlir::Attribute(), 8);
				generator.function_names_type = result_type;
			}
			return value(load(generator, result_type, LLVM::AddressOfOp::create(b, l, generator.function_names)), result_type);
		}
		// A call to the stack walker, which lower_to_llvm defines (define_stack_walker)
		if (name == "capture_stack_trace") {
			mlir::Type usize = usize_type(generator);
			LLVM::LLVMFuncOp walker = generator.module.lookupSymbol<LLVM::LLVMFuncOp>(STACK_WALKER_SYMBOL);
			if (!walker) {
				mlir::OpBuilder::InsertionGuard guard(b);
				b.setInsertionPointToEnd(generator.module.getBody());
				walker = LLVM::LLVMFuncOp::create(b, l, STACK_WALKER_SYMBOL,
					LLVM::LLVMFunctionType::get(usize, { pointer_type(generator), usize, usize }));
			}
			auto call = LLVM::CallOp::create(b, l, walker, mlir::ValueRange{ extract(generator, arguments[0], 1),
				extract(generator, arguments[0], 0), arguments[1] });
			return value(call.getResult(), result_type);
		}
		// A suspended fiber's trace, from the walker lower_to_llvm defines (define_stack_walker)
		if (name == "capture_fiber_stack_trace") {
			mlir::Type usize = usize_type(generator);
			LLVM::LLVMFuncOp walker = generator.module.lookupSymbol<LLVM::LLVMFuncOp>(FIBER_STACK_WALKER_SYMBOL);
			if (!walker) {
				mlir::OpBuilder::InsertionGuard guard(b);
				b.setInsertionPointToEnd(generator.module.getBody());
				walker = LLVM::LLVMFuncOp::create(b, l, FIBER_STACK_WALKER_SYMBOL,
					LLVM::LLVMFunctionType::get(usize, { pointer_type(generator), pointer_type(generator), usize }));
			}
			auto call = LLVM::CallOp::create(b, l, walker, mlir::ValueRange{ arguments[0], extract(generator, arguments[1], 1),
				extract(generator, arguments[1], 0) });
			return value(call.getResult(), result_type);
		}
		// The carrier register, which nothing else uses (docs/calling_convention.md, Carrier Register)
		if (name == "carrier") {
			return value(assembly(generator, pointer_type(generator), {}, carrier_to_operand(generator), "=r,~{memory}"), result_type);
		}
		if (name == "uses_c_library") {
			return value(boolean(generator, generator.c_library), result_type);
		}
		// The thread's carrier block, for callbacks from foreign code, in ELF thread-local storage
		if (name == "set_thread_carrier") {
			if (generator.c_library) {
				LLVM::StoreOp::create(b, l, arguments[0], LLVM::AddressOfOp::create(b, l, thread_carrier_global(generator)));
			}
			return result;
		}
		// One global, the program's, zeroed, which only the runtime uses; a library's is the program's, once it's bound
		if (name == "process_state") {
			LLVM::GlobalOp state = process_state_global(generator);
			if (!state) {
				unsupported(generator, nullptr, "base/runtime's ProcessState isn't what the compiler expects");
				return value(zero_of(generator, pointer_type(generator)), result_type);
			}
			if (generator.options->typed_library) {
				LLVM::GlobalOp shared = process_state_pointer_global(generator, state);
				return value(LLVM::LoadOp::create(b, l, pointer_type(generator), LLVM::AddressOfOp::create(b, l, shared)), result_type);
			}
			return value(LLVM::AddressOfOp::create(b, l, state), result_type);
		}
		if (name == "set_carrier") {
			assembly(generator, mlir::Type(), arguments, operand_to_carrier(generator), "r,~{memory}");
			return result;
		}
		// The named ones, volatile_load_u32, and the generic ones' instances, volatile_load[u32le]
		if (name.starts_with("volatile_load_") || name.starts_with("volatile_load[")) {
			return value(LLVM::LoadOp::create(b, l, llvm_type(generator, result_type), arguments[0],
				static_cast<unsigned>(result_type->size), true), result_type);
		}
		if (name.starts_with("volatile_store_") || name.starts_with("volatile_store[")) {
			LLVM::StoreOp::create(b, l, arguments[1], arguments[0], static_cast<unsigned>(function->input[1].type->size), true);
			return result;
		}
		if (name.starts_with("fence_") && model_checks(generator)
			&& emit_model_call(generator, "model_fence", model_order(ordering_suffix(name)))) {
			return result;
		}
		if (name.starts_with("fence_") || name.starts_with("compiler_fence_")) {
			const bool compiler_only = name.starts_with("compiler_");
			LLVM::FenceOp::create(b, l, ordering_suffix(name), compiler_only ? "singlethread" : "");
			return result;
		}
		/*
		 * A generic atomic is its named form, without the orderings it was given as its last arguments: order, and a
		 * compare-exchange's failure_order, which is passed on
		 */
		if (std::optional<std::string> named = generic_atomic_name(called, name)) {
			size_t orderings = 0;
			for (auto input = function->input.rbegin(); input != function->input.rend() && input->name != nullptr
				&& (text_of(input->name) == "order" || text_of(input->name) == "failure_order"); ++input) {
				++orderings;
			}
			const size_t kept = arguments.size() == function->input.size() && orderings <= arguments.size()
				? arguments.size() - orderings : arguments.size();
			const std::vector<mlir::Value> operands(arguments.begin(), arguments.begin() + static_cast<std::ptrdiff_t>(kept));
			const std::optional<LLVM::AtomicOrdering> failure = generic_failure_ordering(called);
			if ((model_checks(generator) && emit_model_atomic(generator, *named, function, operands, result, failure))
				|| emit_atomic(generator, *named, function, operands, result, failure)) {
				return result;
			}
		}
		if ((name.starts_with("atomic_") || name.starts_with("interlocked_")) && model_checks(generator)
			&& emit_model_atomic(generator, name, function, arguments, result)) {
			return result;
		}
		if ((name.starts_with("atomic_") || name.starts_with("interlocked_")) && emit_atomic(generator, name, function, arguments, result)) {
			return result;
		}
		// base/compiler's functions, which the compiler carries out for compile-time code
		if (called->package_path != nullptr && text_of(called->package_path) == std::format("{}compiler", BASE_PACKAGE_PREFIX)) {
			return emit_compiler_call(generator, name, function, arguments, where);
		}
		// The compiler's services to compile-time code (docs/compilation.md, Compile-Time Execution)
		if (name.starts_with("compile_time_")) {
			return emit_compile_time_service(generator, name, function, arguments, where);
		}
		// Generated assembly, made once (docs/calling_convention.md, Entry Functions)
		if (name == "return_to_user") {
			const ArchType architecture = generator.options->architecture;
			if (!generator.module.lookupSymbol<LLVM::LLVMFuncOp>(RETURN_TO_USER_SYMBOL)) {
				generator.module_assembly.push_back(ArchType::aarch64 == architecture ? return_to_user_assembly_aarch64()
					: ArchType::riscv64 == architecture ? return_to_user_assembly_riscv64() : return_to_user_assembly());
			}
			std::vector<mlir::Type> parameters(arguments.size(), pointer_type(generator));
			LLVM::LLVMFuncOp helper = assembly_function(generator, std::string(RETURN_TO_USER_SYMBOL),
				LLVM::LLVMFunctionType::get(LLVM::LLVMVoidType::get(generator.context), parameters));
			LLVM::CallOp::create(b, l, helper, mlir::ValueRange(arguments));
			return never_returning();
		}
		if (emit_fiber_intrinsic(generator, name, function, arguments, where, result)) {
			return result;
		}
		if (name.starts_with("entry_points[") && ArchType::x86_64 != generator.options->architecture) {
			unsupported(generator, where, "entry_points is x86-64's: on AArch64, aarch64.vector_table makes an entry function's vector "
				"table, and on RISC-V, stvec points at the entry function itself");
			return value(zero_of(generator, pointer_type(generator)), result_type);
		}
		if (name.starts_with("entry_points[") && called->generic_values.size() == 1) {
			Declaration* handler = called->generic_values[0].function;
			if (handler == nullptr || !is_entry_function(static_cast<TypeInfoFunction const*>(handler->value_type))
				|| has_convention(static_cast<TypeInfoFunction const*>(handler->value_type), "syscall_entry")) {
				unsupported(generator, where, "entry_points takes a #calling_convention(.entry) function");
				return value(zero_of(generator, pointer_type(generator)), result_type);
			}
			LLVM::LLVMFuncOp address = function_for(generator, handler);
			return value(entry_points_of(generator, address.getSymName().str()), result_type);
		}
		if (name.starts_with("vector_table[") && called->generic_values.size() == 1) {
			Declaration* handler = called->generic_values[0].function;
			if (handler == nullptr || !is_entry_function(static_cast<TypeInfoFunction const*>(handler->value_type))) {
				unsupported(generator, where, "vector_table takes a #calling_convention(.entry) function");
				return value(zero_of(generator, pointer_type(generator)), result_type);
			}
			const std::string symbol = function_for(generator, handler).getSymName().str();
			const std::string table = symbol + ".vector_table";
			if (!generator.module.lookupSymbol<LLVM::LLVMFuncOp>(table)) {
				generator.module_assembly.push_back(vector_table_aarch64(symbol));
			}
			LLVM::LLVMFuncOp address = assembly_function(generator, table, no_arguments(generator));
			return value(LLVM::AddressOfOp::create(b, l, address), result_type);
		}
		// Each architecture's instructions, from its own package (base/intrinsics/platform.hsc)
		const std::string_view package = called->package_path != nullptr ? std::string_view(*called->package_path) : std::string_view();
		/*
		 * Another architecture's. In compile-time code, compiled for the machine the compiler runs on, like a
		 * constant holding a function that uses it, it can't run, so it traps if it's ever called; anywhere else
		 * it's an error
		 */
		const ArchType architecture = generator.options->architecture;
		if ((package.ends_with("intrinsics/x86_64") && ArchType::x86_64 != architecture)
			|| (package.ends_with("intrinsics/aarch64") && ArchType::aarch64 != architecture)
			|| (package.ends_with("intrinsics/riscv64") && ArchType::riscv64 != architecture)) {
			if (!generator.compile_time) {
				unsupported(generator, where, std::format("{} is another architecture's instruction", full_name));
			}
			LLVM::Trap::create(b, l);
			return result_type != nullptr ? value(zero_of(generator, llvm_type(generator, result_type)), result_type) : result;
		}
		if (package.ends_with("intrinsics/x86_64") && emit_x86_64(generator, name, arguments, function, result)) {
			return result;
		}
		if (package.ends_with("intrinsics/aarch64") && emit_aarch64(generator, name, called, arguments, function, result)) {
			return result;
		}
		if (package.ends_with("intrinsics/riscv64") && emit_riscv64(generator, name, called, arguments, function, result)) {
			return result;
		}
		unsupported(generator, where, std::format("the intrinsic {} can't be generated yet", full_name));
		return result_type != nullptr ? value(zero_of(generator, llvm_type(generator, result_type)), result_type) : result;
	}

	// A function in the compiler, which the JIT finds; not dso_local, since it may be far from the compiled code.
	static LLVM::LLVMFuncOp compiler_function(Generator& generator, const char* symbol, mlir::Type result,
		const std::vector<mlir::Type>& parameters) {

		if (auto existing = generator.module.lookupSymbol<LLVM::LLVMFuncOp>(symbol)) {
			return existing;
		}
		mlir::OpBuilder::InsertionGuard guard(generator.builder);
		generator.builder.setInsertionPointToEnd(generator.module.getBody());
		return LLVM::LLVMFuncOp::create(generator.builder, generator.loc, symbol, LLVM::LLVMFunctionType::get(result, parameters));
	}

	// A number as an i64, for the compiler's services.
	static mlir::Value as_i64(Generator& generator, mlir::Value number) {
		mlir::Type i64 = integer_type(generator, 8);
		const unsigned width = number.getType().getIntOrFloatBitWidth();
		return width == 64 ? number : static_cast<mlir::Value>(LLVM::ZExtOp::create(generator.builder, generator.loc, i64, number));
	}

	// A SourceCodeLocation's file path, line and column, as the compiler's services take them.
	static std::vector<mlir::Value> location_parts(Generator& generator, mlir::Value location, TypeInfo const* type) {
		auto structure = static_cast<TypeInfoStruct const*>(base(type));
		std::vector<mlir::Value> parts;
		size_t offset = 0;
		TypeInfo* member = nullptr;
		std::vector<int64_t> path;
		find_member(generator, structure, intern(std::string("file_path")), offset, member, path);
		mlir::Value file = LLVM::ExtractValueOp::create(generator.builder, generator.loc, location, path);
		parts.push_back(extract(generator, file, 1));
		parts.push_back(extract(generator, file, 0));
		for (const char* field : { "line", "column" }) {
			path.clear();
			find_member(generator, structure, intern(std::string(field)), offset, member, path);
			parts.push_back(as_i64(generator, LLVM::ExtractValueOp::create(generator.builder, generator.loc, location, path)));
		}
		return parts;
	}

	/*
	 * intrinsics.compile_time_log and the rest: calls to the compiler, with strings, views and locations taken
	 * apart into pointers and numbers. Only compile-time code can make them.
	 */
	static Emitted emit_compile_time_service(Generator& generator, std::string_view name, TypeInfoFunction const* function,
		const std::vector<mlir::Value>& arguments, const ast::Node* where) {

		TypeInfo* result_type = function->output.empty() ? nullptr : function->output[0].type;
		if (!generator.compile_time) {
			unsupported(generator, where, std::format("intrinsics.{} is only for compile-time code", name));
			return result_type != nullptr ? value(zero_of(generator, llvm_type(generator, result_type)), result_type) : Emitted{};
		}
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		mlir::Type i64 = integer_type(generator, 8);
		mlir::Type pointer = pointer_type(generator);
		mlir::Type nothing = LLVM::LLVMVoidType::get(generator.context);
		if (name == "compile_time_log") {
			std::vector<mlir::Value> values{ as_i64(generator, arguments[0]), extract(generator, arguments[1], 1),
				extract(generator, arguments[1], 0), extract(generator, arguments[2], 1), extract(generator, arguments[2], 0) };
			for (mlir::Value part : location_parts(generator, arguments[3], function->input[3].type)) {
				values.push_back(part);
			}
			LLVM::LLVMFuncOp log = compiler_function(generator, COMPILE_TIME_LOG_SYMBOL, nothing,
				{ i64, pointer, i64, pointer, i64, pointer, i64, i64, i64 });
			LLVM::CallOp::create(b, l, log, values);
			return Emitted{};
		}
		if (name == "compile_time_allocate") {
			LLVM::LLVMFuncOp allocate = compiler_function(generator, COMPILE_TIME_ALLOCATE_SYMBOL, pointer, { i64, i64 });
			auto call = LLVM::CallOp::create(b, l, allocate, mlir::ValueRange{ as_i64(generator, arguments[0]), as_i64(generator, arguments[1]) });
			return value(call.getResult(), result_type);
		}
		if (name == "compile_time_free") {
			LLVM::CallOp::create(b, l, compiler_function(generator, COMPILE_TIME_FREE_SYMBOL, nothing, { pointer }),
				mlir::ValueRange{ arguments[0] });
			return Emitted{};
		}
		if (name == "compile_time_fail") {
			std::vector<mlir::Value> values{ extract(generator, arguments[0], 1), extract(generator, arguments[0], 0) };
			for (mlir::Value part : location_parts(generator, arguments[1], function->input[1].type)) {
				values.push_back(part);
			}
			LLVM::LLVMFuncOp fail = compiler_function(generator, COMPILE_TIME_FAIL_SYMBOL, nothing, { pointer, i64, pointer, i64, i64, i64 });
			LLVM::CallOp::create(b, l, fail, values);
			return never_returning();
		}
		unsupported(generator, where, std::format("the intrinsic {} can't be generated yet", name));
		return Emitted{};
	}

	/*
	 * A C function the compiler calls a check or a step through, once the build package's code has run, with a
	 * frame: the function, then each argument (8 or 16 bytes each), then room for its boolean result. It gives
	 * the function a carrier block and the compile-time context, like a run's entry does.
	 */
	static mlir::Value callback_caller(Generator& generator, TypeInfoFunction const* callback, const std::string& symbol,
		const ast::Node* where) {

		LLVM::LLVMFuncOp caller = generator.module.lookupSymbol<LLVM::LLVMFuncOp>(symbol);
		if (!caller) {
			mlir::OpBuilder::InsertionGuard guard(generator.builder);
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			caller = LLVM::LLVMFuncOp::create(generator.builder, generator.loc, symbol,
				LLVM::LLVMFunctionType::get(LLVM::LLVMVoidType::get(generator.context), { pointer_type(generator) }));
			mlir::Block* entry = caller.addEntryBlock(generator.builder);
			generator.builder.setInsertionPointToEnd(entry);
			FunctionState state;
			state.declaration = generator.state != nullptr ? generator.state->declaration : nullptr;
			state.entry = entry;
			FunctionState* outer = generator.state;
			generator.state = &state;
			mlir::Value context = enter_compile_time(generator, where);
			mlir::Value frame = entry->getArgument(0);
			std::vector<mlir::Value> operands{ LLVM::LoadOp::create(generator.builder, generator.loc, pointer_type(generator), frame), context };
			size_t offset = 8;
			for (const FunctionInput& input : callback->input) {
				// One too large for registers is passed where it is in the frame, which is the compiler's copy
				mlir::Value at = offset_address(generator, frame, offset);
				operands.push_back(parameter_by_pointer(callback, input) ? at : load(generator, input.type, at));
				offset += (input.type->size + 7) & ~size_t(7);
			}
			const bool through_pointer = result_through_pointer(callback);
			if (through_pointer) {
				operands.insert(operands.begin() + 1, offset_address(generator, frame, offset));
			}
			auto call = LLVM::CallOp::create(generator.builder, generator.loc, function_type(generator, callback, true), operands);
			call.setCConv(convention_of(generator, callback));
			if (!callback->output.empty() && !through_pointer) {
				store(generator, call.getResult(), offset_address(generator, frame, offset));
			}
			LLVM::ReturnOp::create(generator.builder, generator.loc, mlir::ValueRange{});
			generator.state = outer;
		}
		return LLVM::AddressOfOp::create(generator.builder, generator.loc, caller);
	}

	/*
	 * A call to one of base/compiler's functions, like compiler.package_info: each argument in a slot, and the
	 * compiler's service called with the function's name, pointers to them and to where the result goes, the
	 * context, and the calling file.
	 */
	static Emitted emit_compiler_call(Generator& generator, std::string_view name, TypeInfoFunction const* function,
		const std::vector<mlir::Value>& arguments, const ast::Node* where) {

		TypeInfo* result_type = function->output.empty() ? nullptr : function->output[0].type;
		// compiler.satisfies: what the checker worked out, a constant, at compile time or run time
		if (name == "satisfies") {
			auto satisfied = generator.state != nullptr && generator.state->checked != nullptr
				? generator.state->checked->satisfied.find(where) : decltype(generator.state->checked->satisfied)::const_iterator();
			const bool holds = generator.state != nullptr && generator.state->checked != nullptr
				&& satisfied != generator.state->checked->satisfied.end() && satisfied->second;
			return value(boolean(generator, holds), BUILTIN_bool);
		}
		if (!generator.compile_time) {
			unsupported(generator, where, std::format("compiler.{} is only for compile-time code", name));
			return result_type != nullptr ? value(zero_of(generator, llvm_type(generator, result_type)), result_type) : Emitted{};
		}
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		mlir::Type pointer = pointer_type(generator);
		mlir::Type i64 = integer_type(generator, 8);
		const size_t count = std::min(arguments.size(), function->input.size());
		// One more, for the caller of a check or a step
		mlir::Value list = make_raw_slot(generator, LLVM::LLVMArrayType::get(pointer, count + 1), 8);
		for (size_t i = 0; i < count; ++i) {
			mlir::Value slot = make_slot(generator, function->input[i].type);
			store(generator, arguments[i], slot);
			store(generator, slot, offset_address(generator, list, i * 8));
		}
		if ((name == "add_check" || name == "add_step") && count > 0) {
			auto callback = static_cast<TypeInfoFunction const*>(base(function->input[0].type));
			store(generator, callback_caller(generator, callback, std::format("hemera.call_{}", name.substr(4)), where),
				offset_address(generator, list, count * 8));
		}
		mlir::Value result = result_type != nullptr ? make_slot(generator, result_type) : zero_of(generator, pointer);
		if (result_type != nullptr) {
			store_zero(generator, result_type, result);
		}
		const std::string file = current_file(generator);
		LLVM::LLVMFuncOp service = compiler_function(generator, COMPILER_SERVICE_SYMBOL, LLVM::LLVMVoidType::get(generator.context),
			{ pointer, i64, pointer, pointer, i64, pointer, pointer, i64 });
		LLVM::CallOp::create(b, l, service, mlir::ValueRange{ string_bytes(generator, std::string(name)),
			constant_int(generator, i64, static_cast<int64_t>(name.size())), result, list,
			constant_int(generator, i64, static_cast<int64_t>(count)), generator.state->context, string_bytes(generator, file),
			constant_int(generator, i64, static_cast<int64_t>(file.size())) });
		return result_type != nullptr ? location(result, result_type) : Emitted{};
	}

	/*
	 * #code, at compile time (docs/compilation.md, Code Values): what it splices, each as an any, then
	 * compiler.quote_code with the quote's node, which copies the quote with them in it.
	 */
	static Emitted emit_quote(Generator& generator, ast::Node* node) {
		const CheckedNode* found = checked(generator, node);
		if (found == nullptr || found->called == nullptr) {
			unsupported(generator, node, "#code wasn't checked");
			return Emitted{};
		}
		const size_t count = node->children.size();
		mlir::Type any = llvm_type(generator, BUILTIN_any);
		mlir::Value splices = make_raw_slot(generator, LLVM::LLVMArrayType::get(any, std::max<size_t>(count, 1)), 8);
		for (size_t i = 0; i < count; ++i) {
			ast::Node* splice = node->children[i];
			const CheckedNode* spliced = checked(generator, splice);
			// A literal takes its usual type, as it would in a variable
			TypeInfo* expected = spliced != nullptr ? spliced->type : nullptr;
			if (spliced != nullptr) {
				const ValueKind kind = spliced->kind;
				expected = ValueKind::UNTYPED_INTEGER == kind ? BUILTIN_int
					: ValueKind::UNTYPED_FLOAT == kind ? BUILTIN_f64
					: ValueKind::UNTYPED_COMPLEX == kind ? BUILTIN_c128
					: ValueKind::UNTYPED_QUATERNION == kind ? BUILTIN_q256
					: ValueKind::UNTYPED_STRING == kind ? BUILTIN_string
					: ValueKind::UNTYPED_BOOLEAN == kind ? BUILTIN_bool
					: ValueKind::UNTYPED_CHARACTER == kind ? BUILTIN_char
					: ValueKind::TYPE == kind ? BUILTIN_type
					: expected;
			}
			const Emitted emitted = emit_expression(generator, splice, expected);
			store(generator, convert_emitted(generator, emitted, BUILTIN_any), offset_address(generator, splices, i * 16));
		}
		mlir::Value view = make_view(generator, constant_int(generator, usize_type(generator), static_cast<int64_t>(count)), splices);
		mlir::Value quote = constant_int(generator, integer_type(generator, 8), static_cast<int64_t>(reinterpret_cast<uintptr_t>(node)));
		return emit_compiler_call(generator, "quote_code", found->called, { quote, view }, node);
	}

	// Whether a declaration is an intrinsic: a function in base without a body, which isn't #foreign.
	static bool is_intrinsic(Declaration* called) {
		return called != nullptr && called->foreign_library == nullptr && is_base_package(called->package_path)
			&& function_body(called->generic != nullptr ? called->generic : called) == nullptr;
	}

	/*
	 * A call: its arguments matched to the function's parameters like the checker does, in order,
	 * then by name, then defaults; the varargs parameter takes the rest of those in order.
	 */
	static Emitted emit_call(Generator& generator, ast::Node* paren, const std::vector<ast::Node*>& argument_nodes,
		const Emitted& callee, const CheckedNode* found, const std::vector<Emitted>& piped) {

		if (ValueKind::BUILTIN_FUNCTION == callee.kind) {
			return emit_builtin_call(generator, paren, argument_nodes, callee);
		}
		if (ValueKind::VARIANT == callee.kind) {
			auto union_type = static_cast<TypeInfoUnion const*>(base(callee.type));
			const UnionVariant& variant = union_type->variants[callee.variant];
			std::vector<mlir::Value> values;
			for (size_t i = 0; i < argument_nodes.size() && i < variant.types.size(); ++i) {
				values.push_back(emit_as(generator, argument_nodes[i], variant.types[i]));
			}
			return value(make_variant(generator, callee.type, callee.variant, values, variant.types), callee.type);
		}
		TypeInfoFunction const* function = found->called;
		Declaration* called = found->called_declaration;
		/*
		 * compiler.require_any(A(T), B(T)): each alternative run, bracketed so the compiler can tell
		 * whether any of them was met (docs/types.md, Constraints)
		 */
		if (is_compiler_function(called, "require_any")) {
			const TypeInfoFunction bracket;
			emit_compiler_call(generator, "require_any_begin", &bracket, {}, paren);
			for (ast::Node* alternative : argument_nodes) {
				emit_expression(generator, alternative, nullptr);
				emit_compiler_call(generator, "require_any_next", &bracket, {}, paren);
			}
			emit_compiler_call(generator, "require_any_end", &bracket, {}, paren);
			return Emitted{};
		}
		if (function == nullptr) {
			unsupported(generator, paren, "this call can't be generated yet");
			return Emitted{};
		}
		if (called != nullptr && !is_intrinsic(called) && called->foreign_library == nullptr
			&& function_body(called->generic != nullptr ? called->generic : called) == nullptr) {
			unsupported(generator, paren, std::format("calling {}, which has no body, isn't supported yet", text_of(called->name)));
			return Emitted{};
		}
		// In a constant's value, the call would have to run while compiling
		if (!in_function(generator)) {
			unsupported(generator, paren, "a call in a constant's value needs compile-time execution, which isn't supported yet");
			TypeInfo* result_type = function->output.size() == 1 ? function->output[0].type : nullptr;
			return result_type != nullptr ? value(zero_of(generator, llvm_type(generator, result_type)), result_type) : Emitted{};
		}
		// What a pipe passed fills its placeholders in order or by number, or comes first
		std::vector<CallArgument> positional;
		std::vector<std::pair<InternedString, ast::Node*>> named;
		const bool placeholders = std::any_of(argument_nodes.begin(), argument_nodes.end(), is_placeholder);
		if (!placeholders) {
			for (const Emitted& each : piped) {
				positional.push_back({ nullptr, true, each });
			}
		}
		size_t next_piped = 0;
		for (ast::Node* argument : argument_nodes) {
			if (ast::NodeType::UNDERSCORE == argument->node_type && next_piped < piped.size()) {
				positional.push_back({ argument, true, piped[next_piped++] });
			}
			else if (ast::NodeType::PIPE_REORDER_IDENTIFIER == argument->node_type) {
				const size_t number = std::stoul(text_of(argument->value.value).substr(1));
				positional.push_back({ argument, true, piped[number - 1] });
			}
			else if (ast::NodeType::BINARY_OPERATOR == argument->node_type && is_assign(argument)
				&& argument->children.size() == 2 && ast::NodeType::IDENTIFIER == argument->children[0]->node_type) {
				named.emplace_back(argument->children[0]->value.value, argument->children[1]);
			}
			else {
				positional.push_back({ argument, false, {} });
			}
		}
		const std::vector<ParameterNode> parameters = parameter_nodes(called);
		// Intrinsics take values; other calls take a large value as a pointer to a copy (parameter_by_pointer)
		const bool lowered = !is_intrinsic(called);
		std::vector<mlir::Value> arguments;
		size_t next = 0;
		// Which parameter each positional argument went to, where the checker split them around a variadic one
		const std::vector<uint32_t>* split = nullptr;
		if (generator.state != nullptr && generator.state->checked != nullptr) {
			auto found_split = generator.state->checked->argument_parameters.find(paren);
			split = found_split != generator.state->checked->argument_parameters.end() ? &found_split->second : nullptr;
		}
		const auto belongs = [&](size_t argument, size_t parameter) {
			return split == nullptr || (argument < split->size() && (*split)[argument] == parameter);
		};
		for (size_t i = 0; i < function->input.size(); ++i) {
			const FunctionInput& input = function->input[i];
			if (input.is_varargs) {
				/*
				 * A view of them passed on, with the values after it going to the parameters after
				 * the varargs, or the rest in order, in a stack array whose view is passed
				 */
				if (next < positional.size() && belongs(next, i)) {
					const CallArgument& first = positional[next];
					TypeInfo* first_type = first.has_value ? first.given.type : type_at(generator, first.node, nullptr);
					if (is_variant(first_type, TypeInfoVariant::ARRAY)
						&& ArrayType::VIEW == static_cast<TypeInfoArray const*>(base(first_type))->array_type
						&& base(static_cast<TypeInfoArray const*>(base(first_type))->element_type) == base(input.type)) {
						arguments.push_back(first.has_value ? value_of(generator, first.given)
							: value_of(generator, emit_expression(generator, first.node, nullptr)));
						++next;
						continue;
					}
				}
				std::vector<mlir::Value> values;
				for (; next < positional.size() && belongs(next, i); ++next) {
					values.push_back(argument_as(generator, positional[next], input.type));
				}
				mlir::Value data = zero_of(generator, pointer_type(generator));
				if (!values.empty()) {
					data = make_raw_slot(generator, LLVM::LLVMArrayType::get(llvm_type(generator, input.type), values.size()),
						input.type->alignment);
					for (size_t j = 0; j < values.size(); ++j) {
						store(generator, values[j], element_address(generator, data, input.type,
							constant_int(generator, usize_type(generator), static_cast<int64_t>(j))));
					}
				}
				arguments.push_back(make_view(generator, constant_int(generator, usize_type(generator),
					static_cast<int64_t>(values.size())), data));
				continue;
			}
			const bool by_pointer = lowered && parameter_by_pointer(function, input);
			if (next < positional.size() && belongs(next, i)) {
				arguments.push_back(by_pointer ? argument_copy(generator, positional[next++], input.type)
					: argument_as(generator, positional[next++], input.type));
				continue;
			}
			InternedString name = input.name != nullptr ? input.name : (i < parameters.size() ? parameters[i].name : nullptr);
			ast::Node* named_node = nullptr;
			for (const auto& [argument_name, node] : named) {
				if (name != nullptr && *argument_name == *name) {
					named_node = node;
				}
			}
			if (by_pointer && named_node != nullptr) {
				arguments.push_back(is_location_directive(named_node) ? location_address(generator, input.type, named_node)
					: argument_copy(generator, emit_expression(generator, named_node, input.type), input.type));
				continue;
			}
			// A location the caller fills in, passed as the address of a constant (location_address)
			if (by_pointer && named_node == nullptr) {
				const ast::Node* fallback = default_node(called, input, i);
				if (fallback != nullptr && ast::NodeType::DIRECTIVE == fallback->node_type && is_text(fallback->value.value, "#caller_location")) {
					arguments.push_back(location_address(generator, input.type, paren));
					continue;
				}
			}
			mlir::Value given = named_node != nullptr ? emit_as(generator, named_node, input.type)
				: emit_default(generator, called, input, i, input.type, paren);
			arguments.push_back(by_pointer ? value_copy(generator, given, input.type) : given);
		}
		if (is_intrinsic(called)) {
			return emit_intrinsic(generator, called, function, arguments, paren);
		}
		const bool by_name = called != nullptr && DeclarationKind::FUNCTION == called->kind;
		// The context goes first, to the functions that take one: a callback only by name, to its body
		if (takes_context(generator, function, called) && (by_name || !is_callback(generator, function))) {
			arguments.insert(arguments.begin(), generator.state->context);
		}
		// And before that, where results too large for registers go
		mlir::Value results = result_through_pointer(function) ? results_slot(generator, function) : mlir::Value();
		if (results) {
			arguments.insert(arguments.begin(), results);
		}
		/*
		 * A foreign function's callbacks run with this context, which is kept in the carrier block
		 * for the call (docs/calling_convention.md, Calls to Foreign Code)
		 */
		mlir::Value foreign_context_slot;
		mlir::Value outer_foreign_context;
		size_t foreign_context = 0;
		/*
		 * A call through a function value of C's convention, without a context, is foreign code's, as a #foreign
		 * function's is: through a shim that runs it on the thread's own stack, given the function in the carrier
		 * block. From a function without a context there's no carrier block, and it's called directly.
		 */
		mlir::Value indirect_shim;
		mlir::Value carrier;
		// One with structs by value lowers them first, as C passes them, through a function of its own for its type
		ForeignSignature by_value_signature;
		const bool by_value = !by_name && text_of(function->calling_convention) == "c" && has_struct_by_value(function);
		if (by_value) {
			const std::string why = foreign_signature(generator, function, by_value_signature);
			if (!why.empty()) {
				unsupported(generator, paren, why);
				TypeInfo* gives = function->output.empty() ? nullptr : function->output[0].type;
				return gives != nullptr ? value(zero_of(generator, llvm_type(generator, gives)), gives) : Emitted{};
			}
		}
		if (!by_name && text_of(function->calling_convention) == "c" && !takes_context(generator, function, nullptr)
			&& generator.state->context) {
			indirect_shim = indirect_foreign_shim(generator, function, by_value ? &by_value_signature : nullptr, paren);
			size_t foreign_target = 0;
			if (indirect_shim && runtime_offset(generator, "CarrierBlock", "foreign_target", foreign_target)) {
				carrier = assembly(generator, pointer_type(generator), {}, carrier_to_operand(generator), "=r,~{memory}");
				LLVM::StoreOp::create(generator.builder, generator.loc, value_of(generator, callee), offset_address(generator, carrier, foreign_target));
			}
		}
		if (((by_name && called->foreign_library != nullptr) || indirect_shim) && generator.state->context
			&& runtime_offset(generator, "CarrierBlock", "foreign_context", foreign_context)) {
			if (!carrier) {
				carrier = assembly(generator, pointer_type(generator), {}, carrier_to_operand(generator), "=r,~{memory}");
			}
			foreign_context_slot = offset_address(generator, carrier, foreign_context);
			outer_foreign_context = LLVM::LoadOp::create(generator.builder, generator.loc, pointer_type(generator), foreign_context_slot);
			LLVM::StoreOp::create(generator.builder, generator.loc, generator.state->context, foreign_context_slot);
		}
		LLVM::CallOp call;
		if (by_name) {
			LLVM::LLVMFuncOp target = function_for(generator, called);
			auto body = generator.entry_bodies.find(called);
			if (has_convention(function, "c") && body != generator.entry_bodies.end()) {
				target = body->second;
			}
			call = LLVM::CallOp::create(generator.builder, generator.loc, target, arguments);
		}
		else if (by_value) {
			LLVM::LLVMFuncOp& lowers = generator.by_value_calls[function];
			if (!lowers) {
				lowers = foreign_by_value_call(generator, std::format("hemera.by_value_call.{}", generator.by_value_calls.size()),
					function, by_value_signature, nullptr);
			}
			std::vector<mlir::Value> operands{ indirect_shim ? indirect_shim : value_of(generator, callee) };
			operands.insert(operands.end(), arguments.begin(), arguments.end());
			call = LLVM::CallOp::create(generator.builder, generator.loc, lowers, operands);
			call.setCConv(LLVM::cconv::CConv::C);
		}
		else if (indirect_shim) {
			// Through the shim, which calls what's in foreign_target, with the arguments where the function takes them
			std::vector<mlir::Value> operands{ indirect_shim };
			operands.insert(operands.end(), arguments.begin(), arguments.end());
			call = LLVM::CallOp::create(generator.builder, generator.loc, function_type(generator, function, false), operands);
			call.setCConv(LLVM::cconv::CConv::C);
		}
		else {
			// Through a function value: its pointer first
			std::vector<mlir::Value> operands{ value_of(generator, callee) };
			operands.insert(operands.end(), arguments.begin(), arguments.end());
			call = LLVM::CallOp::create(generator.builder, generator.loc,
				function_type(generator, function, takes_context(generator, function, nullptr) && !is_callback(generator, function)), operands);
			call.setCConv(convention_of(generator, function));
		}
		if (foreign_context_slot) {
			LLVM::StoreOp::create(generator.builder, generator.loc, outer_foreign_context, foreign_context_slot);
		}
		/*
		 * A function that starts without a context has no stack check, since there's no carrier
		 * yet, so a checked function it calls stays a call, to keep its check.
		 */
		FunctionState& caller = *generator.state;
		if (TargetStackCheck::Off != generator.options->stack_check && caller.type != nullptr
			&& !takes_context(generator, caller.type, caller.declaration)) {
			call.setNoInlineAttr(generator.builder.getUnitAttr());
		}
		return call_results(generator, function, call, results);
	}

	/*
	 * What follows a value, flat, from start: .member, (arguments), [index] or [type arguments],
	 * and ^, each step's result as the checker recorded it at its node.
	 */
	static Emitted emit_steps(Generator& generator, ast::Node* node, size_t start, Emitted current) {
		for (size_t i = start; i < node->children.size(); ++i) {
			ast::Node* child = node->children[i];
			std::vector<ast::Node*> arguments;
			while (i + 1 < node->children.size() && !is_postfix_marker(node->children[i + 1])) {
				arguments.push_back(node->children[++i]);
			}
			const ast::NodeType type = child->node_type;
			if (ast::NodeType::PAREN_GROUP == type && arguments.empty() && !child->children.empty()) {
				arguments.assign(child->children.begin(), child->children.end());
			}
			ast::Node* at = ast::NodeType::DOT_ACCESS == type && !arguments.empty() ? arguments[0] : child;
			const CheckedNode* found = checked(generator, at);
			if (found == nullptr || ValueKind::POISONED == found->kind) {
				unsupported(generator, at, "this wasn't checked");
				return Emitted{};
			}
			if (ast::NodeType::DOT_ACCESS == type) {
				if (ValueKind::PACKAGE == current.kind) {
					current = emit_name(generator, arguments[0], found, nullptr);
				}
				else if (ValueKind::TYPE == current.kind && ValueKind::VARIANT == found->kind) {
					current = Emitted{};
					current.kind = ValueKind::VARIANT;
					current.type = found->type;
					current.variant = found->variant;
				}
				else if (ValueKind::TYPE == current.kind) {
					// An enum's member
					current = value(constant_int(generator, llvm_type(generator, found->type),
						enum_value(found->type, arguments[0]->value.value)), found->type);
				}
				else {
					current = emit_member(generator, current, arguments[0], found);
				}
			}
			else if (ast::NodeType::PAREN_GROUP == type) {
				bool last_call = true;
				for (size_t j = i + 1; j < node->children.size(); ++j) {
					if (ast::NodeType::PAREN_GROUP == node->children[j]->node_type) {
						last_call = false;
					}
				}
				std::vector<Emitted> piped;
				if (last_call) {
					piped = std::move(generator.piped);
					generator.piped.clear();
				}
				current = emit_call(generator, child, arguments, current, found, piped);
			}
			else if (ast::NodeType::ARRAY_DIMENSION == type) {
				// A generic function named with its arguments and not called, like release_in_place[T]: that instance
				if (ValueKind::GENERIC_FUNCTION == current.kind && ValueKind::VALUE == found->kind && found->declaration != nullptr
					&& DeclarationKind::FUNCTION == found->declaration->kind) {
					current = value(function_value(generator, found->declaration), found->declaration->value_type);
				}
				else if (ValueKind::GENERIC_FUNCTION != current.kind && arguments.size() == 2) {
					current = emit_matrix_element(generator, current, arguments);
				}
				else if (ValueKind::GENERIC_FUNCTION != current.kind) {
					current = emit_index(generator, current, arguments[0], found);
				}
			}
			else {
				current = location(value_of(generator, current), found->type);
			}
			if (ValueKind::RESULTS != current.kind && ValueKind::NOTHING != current.kind) {
				current.kind = found->kind;
				if (found->type != nullptr) {
					current.type = found->type;
				}
				// A relative pointer's place: read as the pointer it holds, through what's stored there
				current.relative = current.address ? found->stored_type : nullptr;
			}
		}
		return current;
	}

	// A name and what follows it.
	static Emitted emit_postfix(Generator& generator, ast::Node* node, TypeInfo* expected) {
		const CheckedNode* whole = checked(generator, node);
		if (whole != nullptr && ValueKind::TYPE == whole->kind) {
			Emitted result;
			result.kind = ValueKind::TYPE;
			result.type = whole->type;
			return result;
		}
		const CheckedNode* head = head_of(generator, node);
		if (node->children.empty() || head == nullptr) {
			return emit_name(generator, node, head != nullptr ? head : whole, expected);
		}
		// For package.Name, the head is Name
		Emitted current = emit_name(generator, head->next > 0 ? node->children[head->next - 1] : node, head,
			node->children.size() == head->next ? expected : nullptr);
		return emit_steps(generator, node, head->next, current);
	}

	// ---------------------------------------------------------------------------------------------
	// Operators

	static bool is_comparison(TokenType op) {
		return TokenType::OPERATOR_EQUAL == op || TokenType::OPERATOR_NOT_EQUAL == op
			|| TokenType::SYM_LT == op || TokenType::SYM_GT == op
			|| TokenType::OPERATOR_LESS_THAN_OR_EQUAL == op || TokenType::OPERATOR_GREATER_THAN_OR_EQUAL == op;
	}

	static bool is_shift(TokenType op) {
		return TokenType::OPERATOR_LEFT_SHIFT == op || TokenType::OPERATOR_RIGHT_SHIFT_ARITHMETIC == op
			|| TokenType::OPERATOR_RIGHT_SHIFT_LOGICAL == op;
	}

	// The type two operands share, as the checker found it: the typed one's, or the one the other converts to.
	static TypeInfo* shared_type(Generator& generator, ast::Node* left, ast::Node* right, TypeInfo* expected) {
		const CheckedNode* left_checked = checked(generator, left);
		const CheckedNode* right_checked = checked(generator, right);
		const bool left_typed = left_checked != nullptr && !is_untyped(left_checked->kind);
		const bool right_typed = right_checked != nullptr && !is_untyped(right_checked->kind);
		// A type, like int in a.type == int, is a type value
		// Endian-specific values are compared as their native types (docs/types.md, Endian-Specific Types)
		TypeInfo* left_type = left_typed && ValueKind::TYPE == left_checked->kind ? BUILTIN_type
			: left_typed ? native_of(left_checked->type) : nullptr;
		TypeInfo* right_type = right_typed && ValueKind::TYPE == right_checked->kind ? BUILTIN_type
			: right_typed ? native_of(right_checked->type) : nullptr;
		if (left_typed && right_typed) {
			return can_implicitly_convert_to(right_type, left_type) ? left_type : right_type;
		}
		if (left_typed) {
			return left_type;
		}
		if (right_typed) {
			return right_type;
		}
		// The widest kind of number: an integer, a float, a complex number, a quaternion
		const auto rank = [](ValueKind each) {
			return ValueKind::UNTYPED_FLOAT == each ? 1 : ValueKind::UNTYPED_COMPLEX == each ? 2 : ValueKind::UNTYPED_QUATERNION == each ? 3 : 0;
		};
		ValueKind kind = left_checked != nullptr ? left_checked->kind : ValueKind::UNTYPED_INTEGER;
		if (right_checked != nullptr && rank(right_checked->kind) > rank(kind)) {
			kind = right_checked->kind;
		}
		return untyped_as(kind, expected);
	}

	static mlir::Value compare(Generator& generator, TokenType op, mlir::Value left, mlir::Value right, TypeInfo const* type) {
		// A complex number or a quaternion: equal when every part is
		if (is_composite(type)) {
			auto composite = static_cast<TypeInfoComposite const*>(base(type));
			mlir::Value equal;
			for (size_t i = 0; i < composite->parts; ++i) {
				mlir::Value same = compare(generator, TokenType::OPERATOR_EQUAL, extract(generator, left, static_cast<int64_t>(i)),
					extract(generator, right, static_cast<int64_t>(i)), composite->part_type);
				equal = equal ? static_cast<mlir::Value>(LLVM::AndOp::create(generator.builder, generator.loc, equal, same)) : same;
			}
			return TokenType::OPERATOR_NOT_EQUAL == op ? negate(generator, equal) : equal;
		}
		if (is_float(type)) {
			const LLVM::FCmpPredicate predicate = TokenType::OPERATOR_EQUAL == op ? LLVM::FCmpPredicate::oeq
				: TokenType::OPERATOR_NOT_EQUAL == op ? LLVM::FCmpPredicate::une
				: TokenType::SYM_LT == op ? LLVM::FCmpPredicate::olt
				: TokenType::SYM_GT == op ? LLVM::FCmpPredicate::ogt
				: TokenType::OPERATOR_LESS_THAN_OR_EQUAL == op ? LLVM::FCmpPredicate::ole
				: LLVM::FCmpPredicate::oge;
			return LLVM::FCmpOp::create(generator.builder, generator.loc, predicate, left, right);
		}
		const bool signed_ = is_signed(type);
		const LLVM::ICmpPredicate predicate = TokenType::OPERATOR_EQUAL == op ? LLVM::ICmpPredicate::eq
			: TokenType::OPERATOR_NOT_EQUAL == op ? LLVM::ICmpPredicate::ne
			: TokenType::SYM_LT == op ? (signed_ ? LLVM::ICmpPredicate::slt : LLVM::ICmpPredicate::ult)
			: TokenType::SYM_GT == op ? (signed_ ? LLVM::ICmpPredicate::sgt : LLVM::ICmpPredicate::ugt)
			: TokenType::OPERATOR_LESS_THAN_OR_EQUAL == op ? (signed_ ? LLVM::ICmpPredicate::sle : LLVM::ICmpPredicate::ule)
			: (signed_ ? LLVM::ICmpPredicate::sge : LLVM::ICmpPredicate::uge);
		return LLVM::ICmpOp::create(generator.builder, generator.loc, predicate, left, right);
	}

	/*
	 * +, -, * or / on two complex numbers or two quaternions (docs/types.md, Complex Numbers and Quaternions): + and - part
	 * by part, * the complex or the Hamilton product, and / the product with the divisor's conjugate, over its norm
	 */
	static mlir::Value composite_arithmetic(Generator& generator, TokenType op, mlir::Value left, mlir::Value right, TypeInfo const* type,
		const ast::Node* where) {

		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		auto composite = static_cast<TypeInfoComposite const*>(base(type));
		const auto add = [&](mlir::Value x, mlir::Value y) { return static_cast<mlir::Value>(LLVM::FAddOp::create(b, l, x, y)); };
		const auto sub = [&](mlir::Value x, mlir::Value y) { return static_cast<mlir::Value>(LLVM::FSubOp::create(b, l, x, y)); };
		const auto mul = [&](mlir::Value x, mlir::Value y) { return static_cast<mlir::Value>(LLVM::FMulOp::create(b, l, x, y)); };
		const auto div = [&](mlir::Value x, mlir::Value y) { return static_cast<mlir::Value>(LLVM::FDivOp::create(b, l, x, y)); };
		const auto parts_of = [&](mlir::Value whole) {
			std::vector<mlir::Value> parts;
			for (size_t i = 0; i < composite->parts; ++i) {
				parts.push_back(extract(generator, whole, static_cast<int64_t>(i)));
			}
			return parts;
		};
		const auto whole_of = [&](const std::vector<mlir::Value>& parts) {
			mlir::Value whole = zero_of(generator, llvm_type(generator, type));
			for (size_t i = 0; i < parts.size(); ++i) {
				whole = insert(generator, whole, parts[i], { static_cast<int64_t>(i) });
			}
			return whole;
		};
		std::vector<mlir::Value> x = parts_of(left);
		std::vector<mlir::Value> y = parts_of(right);
		if (TokenType::OPERATOR_PLUS == op || TokenType::OPERATOR_MINUS == op) {
			std::vector<mlir::Value> result;
			for (size_t i = 0; i < x.size(); ++i) {
				result.push_back(TokenType::OPERATOR_PLUS == op ? add(x[i], y[i]) : sub(x[i], y[i]));
			}
			return whole_of(result);
		}
		if (TokenType::OPERATOR_MULTIPLY != op && TokenType::OPERATOR_DIVIDE != op) {
			unsupported(generator, where, "this operator on complex numbers and quaternions can't be generated yet");
			return left;
		}
		if (TypeInfoVariant::COMPLEX == composite->variant) {
			// (a + bi)(c + di) = (ac - bd) + (ad + bc)i; over c + di, times c - di and over c^2 + d^2
			mlir::Value a = x[0], bi = x[1], c = y[0], d = y[1];
			if (TokenType::OPERATOR_MULTIPLY == op) {
				return whole_of({ sub(mul(a, c), mul(bi, d)), add(mul(a, d), mul(bi, c)) });
			}
			mlir::Value norm = add(mul(c, c), mul(d, d));
			return whole_of({ div(add(mul(a, c), mul(bi, d)), norm), div(sub(mul(bi, c), mul(a, d)), norm) });
		}
		// Quaternions are imag, jmag, kmag, then real: x, y, z and w
		mlir::Value x1 = x[0], y1 = x[1], z1 = x[2], w1 = x[3];
		mlir::Value x2 = y[0], y2 = y[1], z2 = y[2], w2 = y[3];
		mlir::Value norm;
		if (TokenType::OPERATOR_DIVIDE == op) {
			// The divisor's conjugate, its imaginary parts negated, and its norm
			norm = add(add(mul(w2, w2), mul(x2, x2)), add(mul(y2, y2), mul(z2, z2)));
			x2 = LLVM::FNegOp::create(b, l, x2);
			y2 = LLVM::FNegOp::create(b, l, y2);
			z2 = LLVM::FNegOp::create(b, l, z2);
		}
		std::vector<mlir::Value> product{
			add(sub(add(mul(w1, x2), mul(x1, w2)), mul(z1, y2)), mul(y1, z2)),
			add(add(sub(mul(w1, y2), mul(x1, z2)), mul(y1, w2)), mul(z1, x2)),
			add(sub(add(mul(w1, z2), mul(x1, y2)), mul(y1, x2)), mul(z1, w2)),
			sub(sub(sub(mul(w1, w2), mul(x1, x2)), mul(y1, y2)), mul(z1, z2)),
		};
		if (TokenType::OPERATOR_DIVIDE == op) {
			for (mlir::Value& part : product) {
				part = div(part, norm);
			}
		}
		return whole_of(product);
	}

	// Whether value is a scalar integer constant an i64 holds, and which: a vector's lanes and anything computed aren't.
	static bool scalar_constant(mlir::Value value, int64_t& known) {
		if (auto constant = value.getDefiningOp<LLVM::ConstantOp>()) {
			auto integer = llvm::dyn_cast<mlir::IntegerAttr>(constant.getValue());
			if (integer && integer.getValue().getSignificantBits() <= 64) {
				known = integer.getValue().getSExtValue();
				return true;
			}
		}
		return false;
	}

	/*
	 * An integer divisor made safe for LLVM's division and remainder, whose results are undefined for 0, and for the
	 * signed minimum over -1 (docs/operators.md):
	 *
	 * - 0, in any lane, ends the program through context.assertion_handler, as a failed check does, naming where;
	 * - for a signed type, -1 becomes 1, and by_minus_one is set to the lanes that were -1, for the caller to give
	 *   -x as x / -1; x % 1 is already x % -1, 0.
	 *
	 * A constant divisor that is neither needs no check, and by_minus_one is left null; nor does one the bounds prover
	 * proved at least 1 where it divides (CheckedBody::nonzero_divisors), and if it also proved it at most what the type
	 * holds, it can't be -1 either. Outside a function, as in a constant's value, nothing can be checked; the checker has
	 * already refused a constant 0 there.
	 */
	static mlir::Value safe_divisor(Generator& generator, mlir::Value right, bool signed_, const ast::Node* where,
		mlir::Value& by_minus_one) {

		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		int64_t known = 0;
		const bool constant = scalar_constant(right, known);
		if (!in_function(generator) || (constant && known != 0 && !(signed_ && known == -1))) {
			return right;
		}
		bool proven_nonzero = false;
		if (generator.state != nullptr && generator.state->checked != nullptr && !llvm::isa<mlir::VectorType>(right.getType())) {
			auto proven = generator.state->checked->nonzero_divisors.find(where);
			if (proven != generator.state->checked->nonzero_divisors.end()) {
				if (proven->second || !signed_) {
					return right;
				}
				proven_nonzero = true;
			}
		}
		if (!proven_nonzero && (!constant || known == 0)) {
			mlir::Value zero = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, right, constant_int(generator, right.getType(), 0));
			if (llvm::isa<mlir::VectorType>(right.getType())) {
				zero = LLVM::vector_reduce_or::create(b, l, b.getI1Type(), zero);
			}
			emit_if(generator, zero, [&]() {
				fail_check(generator, where, "integer division by zero");
				return true;
			}, nullptr);
		}
		if (!signed_) {
			return right;
		}
		by_minus_one = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, right, constant_signed(generator, right.getType(), -1));
		return LLVM::SelectOp::create(b, l, by_minus_one, constant_int(generator, right.getType(), 1), right);
	}

	/*
	 * left / right, or what that leaves over, as LLVM's instructions give it. A 128-bit integer's is base:runtime's, but
	 * for a power of two, which is a shift.
	 */
	static mlir::Value divided(Generator& generator, mlir::Value left, mlir::Value right, bool signed_, bool remainder) {
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		int64_t known = 0;
		const bool shifts = scalar_constant(right, known) && known > 0 && (known & (known - 1)) == 0;
		if (is_wide_integer(left.getType()) && in_function(generator) && !shifts) {
			return wide_call(generator, remainder ? (signed_ ? "remainder_i128" : "remainder_u128")
				: (signed_ ? "divide_i128" : "divide_u128"), left.getType(), { left, right });
		}
		if (remainder) {
			return signed_ ? static_cast<mlir::Value>(LLVM::SRemOp::create(b, l, left, right))
				: static_cast<mlir::Value>(LLVM::URemOp::create(b, l, left, right));
		}
		return signed_ ? static_cast<mlir::Value>(LLVM::SDivOp::create(b, l, left, right))
			: static_cast<mlir::Value>(LLVM::UDivOp::create(b, l, left, right));
	}

	// An arithmetic, bitwise or shift operator on two values of type.
	static mlir::Value arithmetic(Generator& generator, TokenType op, mlir::Value left, mlir::Value right, TypeInfo const* type,
		const ast::Node* where) {

		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		if (is_composite(type)) {
			return composite_arithmetic(generator, op, left, right, type, where);
		}
		if (is_float(type)) {
			if (TokenType::OPERATOR_PLUS == op) {
				return LLVM::FAddOp::create(b, l, left, right);
			}
			if (TokenType::OPERATOR_MINUS == op) {
				return LLVM::FSubOp::create(b, l, left, right);
			}
			if (TokenType::OPERATOR_MULTIPLY == op) {
				return LLVM::FMulOp::create(b, l, left, right);
			}
			if (TokenType::OPERATOR_DIVIDE == op) {
				return LLVM::FDivOp::create(b, l, left, right);
			}
			unsupported(generator, where, "this operator on floats can't be generated yet");
			return left;
		}
		const bool signed_ = is_signed(type);
		if (TokenType::OPERATOR_PLUS == op) {
			return LLVM::AddOp::create(b, l, left, right);
		}
		if (TokenType::OPERATOR_MINUS == op) {
			return LLVM::SubOp::create(b, l, left, right);
		}
		if (TokenType::OPERATOR_MULTIPLY == op) {
			return LLVM::MulOp::create(b, l, left, right);
		}
		mlir::Value by_minus_one;
		if (TokenType::OPERATOR_DIVIDE == op || TokenType::OPERATOR_MODULUS == op || TokenType::OPERATOR_REMAINDER == op) {
			right = safe_divisor(generator, right, signed_, where, by_minus_one);
		}
		if (TokenType::OPERATOR_DIVIDE == op) {
			if (!signed_) {
				return divided(generator, left, right, false, false);
			}
			// x / -1 is -x, which wraps for the type's minimum, as + - and * do (docs/operators.md)
			mlir::Value quotient = divided(generator, left, right, true, false);
			if (!by_minus_one) {
				return quotient;
			}
			mlir::Value negated = LLVM::SubOp::create(b, l, constant_int(generator, left.getType(), 0), left);
			return LLVM::SelectOp::create(b, l, by_minus_one, negated, quotient);
		}
		if (TokenType::OPERATOR_MODULUS == op || (TokenType::OPERATOR_REMAINDER == op && !signed_)) {
			// % is truncated, like C's
			return divided(generator, left, right, signed_, true);
		}
		if (TokenType::OPERATOR_REMAINDER == op) {
			// %% is floored: the truncated one, plus the divisor when their signs differ
			mlir::Value truncated = divided(generator, left, right, true, true);
			mlir::Value zero = constant_int(generator, left.getType(), 0);
			mlir::Value nonzero = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::ne, truncated, zero);
			mlir::Value signs = LLVM::XOrOp::create(b, l, truncated, right);
			mlir::Value differ = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::slt, signs, zero);
			mlir::Value adjust = LLVM::AndOp::create(b, l, nonzero, differ);
			return LLVM::SelectOp::create(b, l, adjust, LLVM::AddOp::create(b, l, truncated, right), truncated);
		}
		if (TokenType::SYM_AMPERSAND == op) {
			return LLVM::AndOp::create(b, l, left, right);
		}
		if (TokenType::OPERATOR_BITWISE_OR == op) {
			return LLVM::OrOp::create(b, l, left, right);
		}
		if (TokenType::OPERATOR_BITWISE_XOR == op) {
			return LLVM::XOrOp::create(b, l, left, right);
		}
		/*
		 * A shift by the width or more shifts every bit out: 0, or for a signed >> the sign in every bit, as a shift by
		 * width - 1 gives (docs/operators.md). LLVM's shifts are poison there, so the amount is checked unless it's a
		 * constant below the width; shift_count has already kept a wider amount from wrapping as it was narrowed.
		 */
		const bool shifts = TokenType::OPERATOR_LEFT_SHIFT == op || TokenType::OPERATOR_RIGHT_SHIFT_ARITHMETIC == op
			|| TokenType::OPERATOR_RIGHT_SHIFT_LOGICAL == op;
		if (shifts) {
			const auto vector = llvm::dyn_cast<mlir::VectorType>(left.getType());
			const unsigned width = (vector ? vector.getElementType() : left.getType()).getIntOrFloatBitWidth();
			int64_t known = 0;
			const bool in_range = scalar_constant(right, known) && known >= 0 && static_cast<uint64_t>(known) < width;
			mlir::Value too_far = in_range ? mlir::Value()
				: static_cast<mlir::Value>(LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::uge, right,
					constant_int(generator, right.getType(), static_cast<int64_t>(width))));
			if (TokenType::OPERATOR_RIGHT_SHIFT_ARITHMETIC == op && signed_) {
				if (too_far) {
					right = LLVM::SelectOp::create(b, l, too_far, constant_int(generator, right.getType(), static_cast<int64_t>(width) - 1),
						right);
				}
				return LLVM::AShrOp::create(b, l, left, right);
			}
			mlir::Value shifted = TokenType::OPERATOR_LEFT_SHIFT == op ? static_cast<mlir::Value>(LLVM::ShlOp::create(b, l, left, right))
				: static_cast<mlir::Value>(LLVM::LShrOp::create(b, l, left, right));
			return too_far ? static_cast<mlir::Value>(LLVM::SelectOp::create(b, l, too_far, constant_int(generator, left.getType(), 0),
				shifted)) : shifted;
		}
		unsupported(generator, where, "this operator can't be generated yet");
		return left;
	}

	/*
	 * A shift operator's amount, as wide as what's shifted. An amount wider than that is first held to the width, so one
	 * too large for the narrower type still shifts everything out rather than wrapping: a u8 shifted by 256 is 0, not
	 * shifted by 0. rotate_left and rotate_right take theirs from shift_amount, which wraps, as a rotation does.
	 */
	static mlir::Value shift_count(Generator& generator, mlir::Value amount, mlir::Type target) {
		const unsigned from = amount.getType().getIntOrFloatBitWidth();
		const unsigned to = target.getIntOrFloatBitWidth();
		if (from > to) {
			mlir::Value width = constant_int(generator, amount.getType(), static_cast<int64_t>(to));
			mlir::Value over = LLVM::ICmpOp::create(generator.builder, generator.loc, LLVM::ICmpPredicate::ugt, amount, width);
			amount = LLVM::SelectOp::create(generator.builder, generator.loc, over, width, amount);
		}
		return shift_amount(generator, amount, target);
	}

	// A shift's amount, as wide as what's shifted.
	static mlir::Value shift_amount(Generator& generator, mlir::Value amount, mlir::Type target) {
		const unsigned from = amount.getType().getIntOrFloatBitWidth();
		const unsigned to = target.getIntOrFloatBitWidth();
		if (from < to) {
			return LLVM::ZExtOp::create(generator.builder, generator.loc, target, amount);
		}
		if (from > to) {
			return LLVM::TruncOp::create(generator.builder, generator.loc, target, amount);
		}
		return amount;
	}

	static mlir::Value tag_is(Generator& generator, mlir::Value address, TypeInfo const* type, size_t variant, bool equal) {
		mlir::Value tag = union_tag(generator, address, type);
		return LLVM::ICmpOp::create(generator.builder, generator.loc, equal ? LLVM::ICmpPredicate::eq : LLVM::ICmpPredicate::ne,
			tag, constant_int(generator, tag.getType(), static_cast<int64_t>(variant)));
	}

	// What a function returns instead, for x? and or_return: an optional's None, or a result's error.
	static void return_missing(Generator& generator, mlir::Value address, TypeInfo const* type, const ast::Node* where) {
		TypeInfoFunction const* function = generator.state->type;
		if (function == nullptr || function->output.size() != 1) {
			unsupported(generator, where, "? here can't be generated yet");
			::hmir::HemeraReturnOp::create(generator.builder, generator.loc, mlir::ValueRange{});
			return;
		}
		TypeInfo* returned = function->output[0].type;
		const size_t none = variant_named(returned, "None");
		if (none < static_cast<TypeInfoUnion const*>(base(returned))->variants.size()) {
			emit_return(generator, { make_variant(generator, returned, none, {}, {}) });
			return;
		}
		// The error, as the function's result's error
		const UnionVariant& error = static_cast<TypeInfoUnion const*>(base(type))->variants[1];
		mlir::Value missing = load(generator, error.types[0], offset_address(generator, address, error.offsets[0]));
		emit_return(generator, { make_variant(generator, returned, 1, { missing }, { error.types[0] }) });
	}

	// What an optional or result holds, where it is.
	static Emitted held_value(Generator& generator, mlir::Value address, TypeInfo const* type) {
		const UnionVariant& some = static_cast<TypeInfoUnion const*>(base(type))->variants[value_variant(type)];
		// Result[void, E]'s Ok holds nothing
		if (some.types.empty()) {
			return Emitted{};
		}
		return location(offset_address(generator, address, some.offsets.empty() ? 0 : some.offsets[0]), some.types[0]);
	}

	/*
	 * -x for a number, or a vector of them, whose lanes are scalar: every part of a complex number or a quaternion
	 * negated, a float's sign flipped, an integer taken from 0.
	 */
	static mlir::Value negate_number(Generator& generator, mlir::Value operand, TypeInfo const* scalar) {
		if (is_composite(scalar)) {
			auto composite = static_cast<TypeInfoComposite const*>(base(scalar));
			mlir::Value negated = operand;
			for (size_t i = 0; i < composite->parts; ++i) {
				negated = insert(generator, negated, LLVM::FNegOp::create(generator.builder, generator.loc,
					extract(generator, operand, static_cast<int64_t>(i))), { static_cast<int64_t>(i) });
			}
			return negated;
		}
		if (is_float(scalar)) {
			return LLVM::FNegOp::create(generator.builder, generator.loc, operand);
		}
		return LLVM::SubOp::create(generator.builder, generator.loc, constant_int(generator, operand.getType(), 0), operand);
	}

	static Emitted emit_unary(Generator& generator, ast::Node* node, TypeInfo* expected) {
		const TokenType op = node->value.type;
		ast::Node* operand_node = node->children[0];
		const CheckedNode* found = checked(generator, node);
		TypeInfo* result_type = type_at(generator, node, expected);
		if (found != nullptr && ValueKind::TYPE == found->kind) {
			Emitted type;
			type.kind = ValueKind::TYPE;
			type.type = found->type;
			return type;
		}
		if (TokenType::SYM_QUESTION == op || TokenType::KEYWORD_IS_SOME == op || TokenType::KEYWORD_IS_NONE == op
			|| TokenType::KEYWORD_IS_OK == op || TokenType::KEYWORD_IS_ERROR == op
			|| TokenType::KEYWORD_OR_BREAK == op || TokenType::KEYWORD_OR_CONTINUE == op) {
			Emitted operand = emit_expression(generator, operand_node, nullptr);
			mlir::Value address = address_of(generator, operand);
			if (TokenType::KEYWORD_IS_SOME == op || TokenType::KEYWORD_IS_NONE == op || TokenType::KEYWORD_IS_OK == op
				|| TokenType::KEYWORD_IS_ERROR == op) {
				// is_some and is_ok are whether it holds a value, is_none and is_error whether it doesn't
				const bool holds = TokenType::KEYWORD_IS_SOME == op || TokenType::KEYWORD_IS_OK == op;
				return value(tag_is(generator, address, operand.type, value_variant(operand.type), holds), BUILTIN_bool);
			}
			emit_if(generator, tag_is(generator, address, operand.type, value_variant(operand.type), false), [&]() {
				if (TokenType::KEYWORD_OR_BREAK == op) {
					emit_break(generator, 1);
				}
				else if (TokenType::KEYWORD_OR_CONTINUE == op) {
					emit_continue(generator);
				}
				else {
					return_missing(generator, address, operand.type, node);
				}
				return true;
			}, nullptr);
			return held_value(generator, address, operand.type);
		}
		if (TokenType::SYM_AMPERSAND == op) {
			Emitted operand = emit_expression(generator, operand_node, nullptr);
			// A relative pointer's place: a pointer to the relative pointer
			return value(operand.relative != nullptr ? operand.address : address_of(generator, operand), result_type);
		}
		if (TokenType::OPERATOR_DEREFERENCE == op) {
			Emitted operand = emit_expression(generator, operand_node, nullptr);
			return location(value_of(generator, operand), result_type);
		}
		// -m on a matrix: each element negated
		if (is_variant(result_type, TypeInfoVariant::MATRIX) && (TokenType::OPERATOR_MINUS == op || TokenType::OPERATOR_PLUS == op)) {
			Emitted whole = emit_expression(generator, operand_node, result_type);
			if (TokenType::OPERATOR_PLUS == op) {
				return whole;
			}
			auto matrix = static_cast<TypeInfoMatrix const*>(base(result_type));
			mlir::Value source = address_of(generator, whole);
			mlir::Value slot = make_slot(generator, result_type);
			for (size_t i = 0; i < matrix->rows * matrix->columns; ++i) {
				mlir::Value index = constant_int(generator, usize_type(generator), static_cast<int64_t>(i));
				mlir::Value x = load(generator, matrix->element_type, element_address(generator, source, matrix->element_type, index));
				store(generator, negate_number(generator, x, matrix->element_type), element_address(generator, slot, matrix->element_type, index));
			}
			return location(slot, result_type);
		}
		// -a on an array of numbers: 0 - each element, so -0.0 comes from 0.0 as it does for a float alone
		if (TypeInfoArray const* array = arithmetic_array(result_type); array != nullptr
			&& (TokenType::OPERATOR_MINUS == op || TokenType::OPERATOR_PLUS == op)) {
			Emitted whole = emit_expression(generator, operand_node, result_type);
			if (TokenType::OPERATOR_PLUS == op) {
				return whole;
			}
			mlir::Value source = address_of(generator, whole);
			mlir::Value slot = make_slot(generator, result_type);
			TypeInfo* element = array->element_type;
			for (size_t i = 0; i < array->count; ++i) {
				mlir::Value index = constant_int(generator, usize_type(generator), static_cast<int64_t>(i));
				mlir::Value x = load(generator, element, element_address(generator, source, element, index));
				store(generator, negate_number(generator, x, element), element_address(generator, slot, element, index));
			}
			return location(slot, result_type);
		}
		mlir::Value operand = emit_as(generator, operand_node, result_type);
		mlir::Type type = operand.getType();
		if (TokenType::OPERATOR_NOT == op) {
			if (type.getIntOrFloatBitWidth() == 1) {
				return value(LLVM::XOrOp::create(generator.builder, generator.loc, operand, constant_int(generator, type, 1)), result_type);
			}
			// A b16, b32 or b64 is 0 or 1 in a wider integer: true when it's 0
			mlir::Value zero = LLVM::ICmpOp::create(generator.builder, generator.loc, LLVM::ICmpPredicate::eq, operand,
				constant_int(generator, type, 0));
			return value(LLVM::ZExtOp::create(generator.builder, generator.loc, type, zero), result_type);
		}
		if (TokenType::OPERATOR_MINUS == op) {
			// A vector's lanes decide, like -v on floats
			TypeInfo const* scalar = is_variant(result_type, TypeInfoVariant::VECTOR)
				? static_cast<TypeInfoVector const*>(base(result_type))->element_type : result_type;
			return value(negate_number(generator, operand, scalar), result_type);
		}
		if (TokenType::OPERATOR_BITWISE_XOR == op) {
			// A vector of bools' lanes are 0 or 1
			const bool bool_lanes = is_variant(result_type, TypeInfoVariant::VECTOR)
				&& is_variant(static_cast<TypeInfoVector const*>(base(result_type))->element_type, TypeInfoVariant::BOOLEAN);
			return value(LLVM::XOrOp::create(generator.builder, generator.loc, operand, constant_signed(generator, type, bool_lanes ? 1 : -1)),
				result_type);
		}
		return value(operand, result_type);
	}

	// An operand of an operator on vectors: the vector, or an untyped literal or a value of the lane's type in every lane.
	static mlir::Value vector_operand(Generator& generator, ast::Node* node, TypeInfo* type) {
		const CheckedNode* found = checked(generator, node);
		auto vector = static_cast<TypeInfoVector const*>(base(type));
		if (found != nullptr && (is_untyped(found->kind) || (ValueKind::VALUE == found->kind && found->type != nullptr
			&& !is_variant(found->type, TypeInfoVariant::VECTOR)))) {
			return splat(generator, emit_as(generator, node, vector->element_type), llvm_type(generator, type));
		}
		return emit_as(generator, node, type);
	}

	// The vector type of an operator's operands, or null when neither is a vector.
	static TypeInfo* vector_operands(Generator& generator, ast::Node* left, ast::Node* right) {
		for (ast::Node* operand : { left, right }) {
			const CheckedNode* found = operand != nullptr ? checked(generator, operand) : nullptr;
			if (found != nullptr && ValueKind::VALUE == found->kind && is_variant(found->type, TypeInfoVariant::VECTOR)) {
				return found->type;
			}
		}
		return nullptr;
	}

	/*
	 * An operator on vectors, lane by lane: LLVM's operators take vectors as they are, so the scalar
	 * ones do, told the lanes' type. A comparison's lanes become bytes, a vector of bools.
	 */
	static Emitted emit_vector_binary(Generator& generator, ast::Node* node, TokenType op, TypeInfo* type, TypeInfo* result_type) {
		auto vector = static_cast<TypeInfoVector const*>(base(type));
		TypeInfo* lane = vector->element_type;
		mlir::Value left = vector_operand(generator, node->children[0], type);
		ast::Node* right_node = node->children[1];
		if (is_shift(op)) {
			TypeInfo* amount_type = type_at(generator, right_node, BUILTIN_usize);
			mlir::Value amount;
			if (is_variant(amount_type, TypeInfoVariant::VECTOR)) {
				amount = emit_as(generator, right_node, amount_type);
			}
			else {
				mlir::Type lane_type = llvm::cast<mlir::VectorType>(left.getType()).getElementType();
				amount = splat(generator, shift_count(generator, emit_as(generator, right_node, amount_type), lane_type), left.getType());
			}
			return value(arithmetic(generator, op, left, amount, lane, node), type);
		}
		mlir::Value right = vector_operand(generator, right_node, type);
		if (is_comparison(op)) {
			mlir::Value lanes = compare(generator, op, left, right, lane);
			return value(LLVM::ZExtOp::create(generator.builder, generator.loc, llvm_type(generator, result_type), lanes), result_type);
		}
		return value(arithmetic(generator, op, left, right, lane, node), type);
	}

	/*
	 * A swizzle's elements (docs/types.md, Arrays as Vectors): 1 to 4 letters, all of x y z w or all of r g b a, each an
	 * element of an array of count, in order, as the checker's swizzle_indices reads them.
	 */
	static bool array_swizzle(std::string_view name, size_t count, std::vector<int64_t>& indices) {
		if (name.empty() || name.size() > 4 || count == 0 || count > 4) {
			return false;
		}
		for (std::string_view letters : { std::string_view("xyzw"), std::string_view("rgba") }) {
			std::vector<int64_t> found;
			for (char c : name) {
				const size_t at = letters.find(c);
				if (at == std::string_view::npos || at >= count) {
					found.clear();
					break;
				}
				found.push_back(static_cast<int64_t>(at));
			}
			if (found.size() == name.size()) {
				indices = std::move(found);
				return true;
			}
		}
		return false;
	}

	/*
	 * An array's swizzle: one element, where it is when the array is somewhere; or several, copied into a new array,
	 * which remembers where they came from for an assignment through it.
	 */
	static Emitted emit_swizzle(Generator& generator, const Emitted& current, TypeInfoArray const* array,
		const std::vector<int64_t>& indices, TypeInfo* result_type) {

		TypeInfo* element = array->element_type;
		if (indices.size() == 1) {
			if (current.address) {
				return location(element_address(generator, current.address, element,
					constant_int(generator, usize_type(generator), indices[0])), element);
			}
			return value(extract(generator, current.value, indices[0]), element);
		}
		mlir::Value slot = make_slot(generator, result_type);
		for (size_t i = 0; i < indices.size(); ++i) {
			mlir::Value part = current.address
				? load(generator, element, element_address(generator, current.address, element, constant_int(generator, usize_type(generator), indices[i])))
				: extract(generator, current.value, indices[i]);
			store(generator, part, element_address(generator, slot, element, constant_int(generator, usize_type(generator), static_cast<int64_t>(i))));
		}
		Emitted copy = location(slot, result_type);
		if (current.address) {
			copy.swizzle_base = current.address;
			copy.swizzle = indices;
		}
		return copy;
	}

	// The array an operator works on element by element: a fixed array of numbers, or null (docs/types.md, Arrays as Vectors).
	static TypeInfoArray const* arithmetic_array(TypeInfo const* type) {
		if (!is_variant(type, TypeInfoVariant::ARRAY)) {
			return nullptr;
		}
		auto array = static_cast<TypeInfoArray const*>(base(type));
		return ArrayType::STATIC == array->array_type && (is_variant(array->element_type, TypeInfoVariant::INTEGER) || is_float(array->element_type)
			|| is_composite(array->element_type)) ? array : nullptr;
	}

	/*
	 * Each element of result at result_address, the operator on left's and right's: each either an array of result's
	 * type, at an address, or a number, for every element. Unrolled for a short array, a loop over a long one.
	 */
	static void array_arithmetic(Generator& generator, TokenType op, TypeInfoArray const* array, mlir::Value left, bool left_array,
		mlir::Value right, bool right_array, mlir::Value result_address, const ast::Node* where) {

		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		TypeInfo* element = array->element_type;
		auto at = [&](mlir::Value index) {
			mlir::Value x = left_array ? load(generator, element, element_address(generator, left, element, index)) : left;
			mlir::Value y = right_array ? load(generator, element, element_address(generator, right, element, index)) : right;
			store(generator, arithmetic(generator, op, x, y, element, where), element_address(generator, result_address, element, index));
		};
		if (array->count <= 16) {
			for (size_t i = 0; i < array->count; ++i) {
				at(constant_int(generator, usize_type(generator), static_cast<int64_t>(i)));
			}
			return;
		}
		mlir::Value index = make_slot(generator, BUILTIN_usize);
		store(generator, constant_int(generator, usize_type(generator), 0), index);
		emit_loop(generator, true, [&]() {
			mlir::Value i = load(generator, BUILTIN_usize, index);
			mlir::Value done = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::uge, i,
				constant_int(generator, usize_type(generator), static_cast<int64_t>(array->count)));
			emit_if(generator, done, [&]() {
				emit_break(generator, 1);
				return true;
			}, nullptr);
			at(i);
			store(generator, LLVM::AddOp::create(b, l, i, constant_int(generator, usize_type(generator), 1)), index);
			return false;
		});
	}

	// An operand of an array's arithmetic: the array's address, or the number, of its element type.
	static mlir::Value array_operand(Generator& generator, ast::Node* node, TypeInfo* type, bool& is_array) {
		TypeInfo* own = type_at(generator, node, nullptr);
		is_array = own != nullptr && arithmetic_array(own) != nullptr;
		if (is_array) {
			return address_of(generator, emit_expression(generator, node, type));
		}
		return emit_as(generator, node, arithmetic_array(type)->element_type);
	}

	/*
	 * An operator on a matrix, into a new place of result_type (docs/types.md, Matrices): + and - element by element;
	 * * the matrix product, a matrix times a column, a row times a matrix, or every element times a number. left and
	 * right are where a matrix or an array is, or the number itself.
	 */
	static mlir::Value matrix_operation(Generator& generator, TokenType op, mlir::Value left, TypeInfo const* left_type, mlir::Value right,
		TypeInfo const* right_type, TypeInfo* result_type, const ast::Node* where) {

		auto matrix_of_type = [](TypeInfo const* type) {
			return is_variant(type, TypeInfoVariant::MATRIX) ? static_cast<TypeInfoMatrix const*>(base(type)) : nullptr;
		};
		TypeInfoMatrix const* a = matrix_of_type(left_type);
		TypeInfoMatrix const* b = matrix_of_type(right_type);
		TypeInfo* element = (a != nullptr ? a : b)->element_type;
		mlir::Value result = make_slot(generator, result_type);
		auto at = [&](mlir::Value data, size_t index) {
			return element_address(generator, data, element, constant_int(generator, usize_type(generator), static_cast<int64_t>(index)));
		};
		auto read = [&](mlir::Value data, size_t index) {
			return load(generator, element, at(data, index));
		};
		const bool left_array = is_variant(left_type, TypeInfoVariant::ARRAY);
		const bool right_array = is_variant(right_type, TypeInfoVariant::ARRAY);
		if (TokenType::OPERATOR_MULTIPLY == op && a != nullptr && b != nullptr) {
			// rows × k times k × columns: each element the sum of a row's and a column's products
			for (size_t column = 0; column < b->columns; ++column) {
				for (size_t row = 0; row < a->rows; ++row) {
					mlir::Value sum;
					for (size_t k = 0; k < a->columns; ++k) {
						mlir::Value product = arithmetic(generator, TokenType::OPERATOR_MULTIPLY, read(left, k * a->rows + row),
							read(right, column * b->rows + k), element, where);
						sum = sum ? arithmetic(generator, TokenType::OPERATOR_PLUS, sum, product, element, where) : product;
					}
					store(generator, sum, at(result, column * a->rows + row));
				}
			}
			return result;
		}
		if (TokenType::OPERATOR_MULTIPLY == op && (left_array || right_array)) {
			// A column, matrix × v: each row's products summed; or a row, v × matrix: each column's
			TypeInfoMatrix const* m = a != nullptr ? a : b;
			const size_t outputs = a != nullptr ? m->rows : m->columns;
			const size_t inner = a != nullptr ? m->columns : m->rows;
			for (size_t out = 0; out < outputs; ++out) {
				mlir::Value sum;
				for (size_t k = 0; k < inner; ++k) {
					mlir::Value product = a != nullptr
						? arithmetic(generator, TokenType::OPERATOR_MULTIPLY, read(left, k * m->rows + out), read(right, k), element, where)
						: arithmetic(generator, TokenType::OPERATOR_MULTIPLY, read(left, k), read(right, out * m->rows + k), element, where);
					sum = sum ? arithmetic(generator, TokenType::OPERATOR_PLUS, sum, product, element, where) : product;
				}
				store(generator, sum, at(result, out));
			}
			return result;
		}
		// Element by element: two matrices, or one and a number
		TypeInfoMatrix const* m = a != nullptr ? a : b;
		for (size_t i = 0; i < m->rows * m->columns; ++i) {
			mlir::Value x = a != nullptr ? read(left, i) : left;
			mlir::Value y = b != nullptr ? read(right, i) : right;
			store(generator, arithmetic(generator, op, x, y, element, where), at(result, i));
		}
		return result;
	}

	// An operand of a matrix's operator: where a matrix or an array is, or the number, as the matrix's element.
	static mlir::Value matrix_operand(Generator& generator, ast::Node* node, TypeInfo* element, TypeInfo*& type) {
		type = type_at(generator, node, nullptr);
		if (is_variant(type, TypeInfoVariant::MATRIX) || is_variant(type, TypeInfoVariant::ARRAY)) {
			return address_of(generator, emit_expression(generator, node, type));
		}
		type = element;
		return emit_as(generator, node, element);
	}

	/*
	 * The text of a constant string joined with +, like "Version " + VERSION, as the checker allows only of constant
	 * strings: string literals, constants named, in this body or another declaration's, and + of them. Whether it's one,
	 * having added its text to text. body is what node was checked in.
	 */
	static bool constant_text(Generator& generator, const CheckedBody* body, const ast::Node* node, std::string& text,
		int depth = 0) {

		if (node == nullptr || body == nullptr || depth > 64) {
			return false;
		}
		if (ast::NodeType::BINARY_OPERATOR == node->node_type) {
			return TokenType::OPERATOR_PLUS == node->value.type && node->children.size() == 2
				&& constant_text(generator, body, node->children[0], text, depth + 1)
				&& constant_text(generator, body, node->children[1], text, depth + 1);
		}
		if (TokenType::LITERAL_STRING == node->value.type && node->children.empty()) {
			text += ast::string_value(node);
			return true;
		}
		if (ast::NodeType::IDENTIFIER != node->node_type) {
			return false;
		}
		auto found = body->heads.find(node);
		if (found == body->heads.end()) {
			found = body->nodes.find(node);
			if (found == body->nodes.end()) {
				return false;
			}
		}
		const CheckedNode& name = found->second;
		// Another package's constant, like lib.NEWLINE, is a head whose steps the package name took all of
		if (!node->children.empty() && name.next != node->children.size()) {
			return false;
		}
		// A constant of the function's own, like s :: "x" + VERSION
		if (name.local != nullptr) {
			auto local = generator.state != nullptr ? generator.state->constants.find(name.local) : decltype(generator.state->constants)::iterator();
			return generator.state != nullptr && local != generator.state->constants.end()
				&& constant_text(generator, body, local->second, text, depth + 1);
		}
		Declaration* declaration = name.declaration;
		if (declaration == nullptr || DeclarationKind::VALUE != declaration->kind || declaration->node == nullptr) {
			return false;
		}
		return constant_text(generator, declaration->checked.get(), definition_value(declaration->node), text, depth + 1);
	}

	static Emitted emit_binary(Generator& generator, ast::Node* node, TypeInfo* expected) {
		const TokenType op = node->value.type;
		ast::Node* left_node = node->children[0];
		ast::Node* right_node = node->children.size() > 1 ? node->children[1] : nullptr;
		TypeInfo* result_type = type_at(generator, node, expected);
		if (TokenType::OPERATOR_PIPE == op) {
			// a |> f(b): f(a, b), with each of a's results
			Emitted left = emit_expression(generator, left_node, nullptr);
			std::vector<Emitted> piped;
			if (ValueKind::RESULTS == left.kind) {
				for (size_t i = 0; i < left.results.size(); ++i) {
					piped.push_back(value(extract(generator, left.value, static_cast<int64_t>(i)), left.results[i]));
				}
			}
			else if (ValueKind::NOTHING != left.kind) {
				piped.push_back(left);
			}
			generator.piped = std::move(piped);
			Emitted right = emit_postfix(generator, right_node, nullptr);
			Emitted result = emit_steps(generator, node, 2, right);
			generator.piped.clear();
			return result;
		}
		if (TokenType::KEYWORD_OR_ELSE == op || TokenType::KEYWORD_OR_RETURN == op) {
			Emitted left = emit_expression(generator, left_node, nullptr);
			mlir::Value address = address_of(generator, left);
			Emitted held = held_value(generator, address, left.type);
			if (TokenType::KEYWORD_OR_RETURN == op) {
				emit_if(generator, tag_is(generator, address, left.type, value_variant(left.type), false), [&]() {
					TypeInfoFunction const* function = generator.state->type;
					if (function->output.empty()) {
						emit_return(generator, {});
					}
					else {
						emit_return(generator, { emit_as(generator, right_node, function->output[0].type) });
					}
					return true;
				}, nullptr);
				return held;
			}
			// or_else { ... }: the block's statements when there's nothing to unwrap; it leaves unless Ok holds nothing
			if (ast::NodeType::BLOCK == right_node->node_type) {
				emit_if(generator, tag_is(generator, address, left.type, value_variant(left.type), false), [&]() {
					emit_scope(generator, [&]() {
						return emit_block(generator, right_node, mlir::Value(), nullptr);
					});
					if (held.type == nullptr) {
						return false;
					}
					LLVM::UnreachableOp::create(generator.builder, generator.loc);
					return true;
				}, nullptr);
				return held;
			}
			// Result[void, E]: on an error, the default runs, for what it does
			if (held.type == nullptr) {
				emit_if(generator, tag_is(generator, address, left.type, value_variant(left.type), false), [&]() {
					if (emit_expression(generator, right_node, nullptr).never_returns) {
						LLVM::UnreachableOp::create(generator.builder, generator.loc);
						return true;
					}
					return false;
				}, nullptr);
				return Emitted{};
			}
			mlir::Value slot = make_slot(generator, held.type);
			emit_if(generator, tag_is(generator, address, left.type, value_variant(left.type), true), [&]() {
				store(generator, value_of(generator, held), slot);
				return false;
			}, [&]() {
				// A default that never returns, like a call that stops the program, ends here
				Emitted otherwise = emit_expression(generator, right_node, held.type);
				if (otherwise.never_returns) {
					LLVM::UnreachableOp::create(generator.builder, generator.loc);
					return true;
				}
				if (ValueKind::VARIANT == otherwise.kind) {
					store(generator, convert(generator, make_variant(generator, otherwise.type, otherwise.variant, {}, {}), otherwise.type, held.type), slot);
					return false;
				}
				store(generator, convert_emitted(generator, otherwise, held.type), slot);
				return false;
			});
			return location(slot, held.type);
		}
		if ((TokenType::OPERATOR_AND == op || TokenType::OPERATOR_OR == op) && !in_function(generator)) {
			/*
			 * In a constant's value, outside any function, where there's nowhere to branch: both sides, since neither
			 * can do anything (a constant whose value calls a function is run at compile time instead)
			 */
			mlir::Value left = emit_condition(generator, left_node);
			mlir::Value right = emit_condition(generator, right_node);
			return value(TokenType::OPERATOR_AND == op
				? static_cast<mlir::Value>(LLVM::AndOp::create(generator.builder, generator.loc, left, right))
				: static_cast<mlir::Value>(LLVM::OrOp::create(generator.builder, generator.loc, left, right)), BUILTIN_bool);
		}
		if (TokenType::OPERATOR_AND == op || TokenType::OPERATOR_OR == op) {
			// The right only if it's needed
			mlir::Value slot = make_slot(generator, BUILTIN_bool);
			mlir::Value left = emit_condition(generator, left_node);
			store(generator, left, slot);
			emit_if(generator, TokenType::OPERATOR_AND == op ? left : negate(generator, left), [&]() {
				store(generator, emit_condition(generator, right_node), slot);
				return false;
			}, nullptr);
			return location(slot, BUILTIN_bool);
		}
		if (TypeInfo* vector = vector_operands(generator, left_node, right_node); vector != nullptr && right_node != nullptr) {
			return emit_vector_binary(generator, node, op, vector, result_type);
		}
		// Matrices' arithmetic: whichever side is one, and an array with it is a row or a column
		if (right_node != nullptr && !is_comparison(op)) {
			TypeInfo* left_own = type_at(generator, left_node, nullptr);
			TypeInfo* right_own = type_at(generator, right_node, nullptr);
			TypeInfo const* matrix = is_variant(left_own, TypeInfoVariant::MATRIX) ? left_own
				: is_variant(right_own, TypeInfoVariant::MATRIX) ? right_own : nullptr;
			if (matrix != nullptr) {
				TypeInfo* element = static_cast<TypeInfoMatrix const*>(base(matrix))->element_type;
				TypeInfo* left_type = nullptr;
				TypeInfo* right_type = nullptr;
				mlir::Value left = matrix_operand(generator, left_node, element, left_type);
				mlir::Value right = matrix_operand(generator, right_node, element, right_type);
				return location(matrix_operation(generator, op, left, left_type, right, right_type, result_type, node), result_type);
			}
		}
		// Arrays of numbers element by element (docs/types.md, Arrays as Vectors)
		if (TypeInfoArray const* array = arithmetic_array(result_type); array != nullptr && right_node != nullptr && !is_comparison(op)) {
			bool left_array = false;
			bool right_array = false;
			mlir::Value left = array_operand(generator, left_node, result_type, left_array);
			mlir::Value right = array_operand(generator, right_node, result_type, right_array);
			mlir::Value slot = make_slot(generator, result_type);
			array_arithmetic(generator, op, array, left, left_array, right, right_array, slot, node);
			return location(slot, result_type);
		}
		if (is_comparison(op)) {
			TypeInfo* type = shared_type(generator, left_node, right_node, nullptr);
			// An optional string against a string is told apart below: a string isn't made of one that may hold none
			const bool of_optional = is_variant(type_at(generator, left_node, nullptr), TypeInfoVariant::UNION)
				|| is_variant(type_at(generator, right_node, nullptr), TypeInfoVariant::UNION);
			if ((TokenType::OPERATOR_EQUAL == op || TokenType::OPERATOR_NOT_EQUAL == op) && is_variant(type, TypeInfoVariant::STRING)
				&& !static_cast<TypeInfoString const*>(base(type))->is_raw && !of_optional) {
				mlir::Value same = strings_equal(generator, emit_as(generator, left_node, type), emit_as(generator, right_node, type));
				return value(TokenType::OPERATOR_EQUAL == op ? same : negate(generator, same), BUILTIN_bool);
			}
			// An optional against null: whether it holds nothing, like is_none
			const bool left_null = TokenType::KEYWORD_NULL == left_node->value.type;
			if ((TokenType::OPERATOR_EQUAL == op || TokenType::OPERATOR_NOT_EQUAL == op) && is_variant(type, TypeInfoVariant::UNION)
				&& right_node != nullptr && (left_null || TokenType::KEYWORD_NULL == right_node->value.type)) {
				Emitted operand = emit_expression(generator, left_null ? right_node : left_node, type);
				mlir::Value address = address_of(generator, operand);
				return value(tag_is(generator, address, operand.type, value_variant(operand.type), TokenType::OPERATOR_NOT_EQUAL == op), BUILTIN_bool);
			}
			/*
			 * An optional against a value of what it holds, like error != OsError.NotFound: equal when it
			 * holds a value, and that value is equal
			 */
			if (TokenType::OPERATOR_EQUAL == op || TokenType::OPERATOR_NOT_EQUAL == op) {
				/*
				 * A type written as an operand, like Optional[string] in a.type == Optional[string], is a type value, not
				 * an optional, whatever type it names
				 */
				const auto operand_type = [&](ast::Node* operand) -> TypeInfo* {
					if (operand == nullptr) {
						return nullptr;
					}
					const CheckedNode* found = checked(generator, operand);
					return found != nullptr && ValueKind::TYPE == found->kind ? BUILTIN_type : type_at(generator, operand, nullptr);
				};
				TypeInfo* left_type = operand_type(left_node);
				TypeInfo* right_type = operand_type(right_node);
				const auto optional = [](TypeInfo const* t) {
					if (!is_variant(t, TypeInfoVariant::UNION)) {
						return false;
					}
					auto union_type = static_cast<TypeInfoUnion const*>(base(t));
					const size_t some = union_type->value_index();
					return union_type->variants.size() == 2 && variant_named(t, "None") < 2 && variant_named(t, "None") != some
						&& union_type->variants[some].types.size() == 1;
				};
				// What compares part by part, where it is, rather than as one value (values_equal)
				const auto has_parts = [](TypeInfo const* t) {
					return is_variant(t, TypeInfoVariant::STRUCT) || is_variant(t, TypeInfoVariant::UNION) || is_variant(t, TypeInfoVariant::MATRIX)
						|| (is_variant(t, TypeInfoVariant::ARRAY) && ArrayType::STATIC == static_cast<TypeInfoArray const*>(base(t))->array_type);
				};
				const bool left_optional = optional(left_type);
				const bool right_optional = optional(right_type);
				// Two optionals: equal when both hold nothing, or both hold values that are equal
				if (left_optional && right_optional && !has_parts(held_type(type))) {
					TypeInfo* held = held_type(type);
					mlir::Value left_address = address_of(generator, emit_expression(generator, left_node, type));
					mlir::Value right_address = address_of(generator, emit_expression(generator, right_node, type));
					mlir::Value left_some = tag_is(generator, left_address, type, value_variant(type), true);
					mlir::Value right_some = tag_is(generator, right_address, type, value_variant(type), true);
					mlir::Value slot = make_slot(generator, BUILTIN_bool);
					// Both or neither hold a value; if neither, that's equal
					store(generator, compare(generator, TokenType::OPERATOR_EQUAL, left_some, right_some, BUILTIN_bool), slot);
					emit_if(generator, LLVM::AndOp::create(generator.builder, generator.loc, left_some, right_some), [&]() {
						mlir::Value left = value_of(generator, held_value(generator, left_address, type));
						mlir::Value right = value_of(generator, held_value(generator, right_address, type));
						store(generator, is_variant(held, TypeInfoVariant::STRING) && !static_cast<TypeInfoString const*>(base(held))->is_raw
							? strings_equal(generator, left, right) : compare(generator, TokenType::OPERATOR_EQUAL, left, right, held), slot);
						return false;
					}, nullptr);
					mlir::Value equal = load(generator, BUILTIN_bool, slot);
					return value(TokenType::OPERATOR_EQUAL == op ? equal : negate(generator, equal), BUILTIN_bool);
				}
				if (left_optional != right_optional) {
					ast::Node* optional_node = left_optional ? left_node : right_node;
					ast::Node* other_node = left_optional ? right_node : left_node;
					TypeInfo* optional_type = left_optional ? left_type : right_type;
					TypeInfo* held_type = static_cast<TypeInfoUnion const*>(base(optional_type))->variants[value_variant(optional_type)].types[0];
					Emitted operand = emit_expression(generator, optional_node, optional_type);
					mlir::Value address = address_of(generator, operand);
					// Worked out whether or not the optional holds a value, as any operand is
					const bool parts = has_parts(held_type);
					mlir::Value other = parts ? make_slot(generator, held_type) : emit_as(generator, other_node, held_type);
					if (parts) {
						store_emitted(generator, emit_expression(generator, other_node, held_type), held_type, other);
					}
					mlir::Value slot = make_slot(generator, BUILTIN_bool);
					store(generator, boolean(generator, false), slot);
					emit_if(generator, tag_is(generator, address, optional_type, value_variant(optional_type), true), [&]() {
						if (parts) {
							mlir::Value held = address_of(generator, held_value(generator, address, optional_type));
							store(generator, values_equal(generator, held, other, held_type), slot);
							return false;
						}
						mlir::Value held = value_of(generator, held_value(generator, address, optional_type));
						mlir::Value same;
						if (is_variant(held_type, TypeInfoVariant::STRING) && !static_cast<TypeInfoString const*>(base(held_type))->is_raw) {
							same = strings_equal(generator, held, other);
						}
						else {
							same = compare(generator, TokenType::OPERATOR_EQUAL, held, other, held_type);
						}
						store(generator, same, slot);
						return false;
					}, nullptr);
					mlir::Value equal = load(generator, BUILTIN_bool, slot);
					return value(TokenType::OPERATOR_EQUAL == op ? equal : negate(generator, equal), BUILTIN_bool);
				}
			}
			// Arrays and matrices element by element, structs member by member, tagged unions by their variant and its values
			if ((TokenType::OPERATOR_EQUAL == op || TokenType::OPERATOR_NOT_EQUAL == op) && (is_variant(type, TypeInfoVariant::STRUCT)
				|| is_variant(type, TypeInfoVariant::UNION) || is_variant(type, TypeInfoVariant::ARRAY)
				|| is_variant(type, TypeInfoVariant::MATRIX))) {
				mlir::Value left_address = address_of(generator, emit_expression(generator, left_node, type));
				mlir::Value right_address = address_of(generator, emit_expression(generator, right_node, type));
				mlir::Value equal = values_equal(generator, left_address, right_address, type);
				return value(TokenType::OPERATOR_EQUAL == op ? equal : negate(generator, equal), BUILTIN_bool);
			}
			if (is_variant(type, TypeInfoVariant::STRING) || is_variant(type, TypeInfoVariant::STRUCT) || is_variant(type, TypeInfoVariant::UNION)
				|| is_variant(type, TypeInfoVariant::ARRAY)) {
				unsupported(generator, node, std::format("comparing {} values can't be generated yet", to_string(type)));
				return value(boolean(generator, false), BUILTIN_bool);
			}
			mlir::Value left = emit_as(generator, left_node, type);
			mlir::Value right = emit_as(generator, right_node, type);
			return value(compare(generator, op, left, right, type), BUILTIN_bool);
		}
		if (is_shift(op)) {
			mlir::Value left = emit_as(generator, left_node, result_type);
			mlir::Value amount = emit_as(generator, right_node, type_at(generator, right_node, BUILTIN_usize));
			return value(arithmetic(generator, op, left, shift_count(generator, amount, left.getType()), result_type, node),
				result_type);
		}
		// Pointer arithmetic: a raw pointer and a count of bytes
		if (is_variant(result_type, TypeInfoVariant::POINTER) && !static_cast<TypeInfoPointer const*>(base(result_type))->is_relative) {
			mlir::Value pointer = emit_as(generator, left_node, result_type);
			mlir::Value amount = emit_as(generator, right_node, BUILTIN_int);
			if (TokenType::OPERATOR_MINUS == op) {
				amount = LLVM::SubOp::create(generator.builder, generator.loc, constant_int(generator, amount.getType(), 0), amount);
			}
			llvm::SmallVector<LLVM::GEPArg> indices{ amount };
			return value(LLVM::GEPOp::create(generator.builder, generator.loc, pointer_type(generator), integer_type(generator, 1),
				pointer, indices), result_type);
		}
		if (is_variant(result_type, TypeInfoVariant::STRING)) {
			std::string text;
			if (generator.state != nullptr && constant_text(generator, generator.state->checked, node, text)) {
				return value(string_value(generator, text, result_type), result_type);
			}
			unsupported(generator, node, "joining strings can't be generated yet");
			return value(zero_of(generator, llvm_type(generator, result_type)), result_type);
		}
		mlir::Value left = emit_as(generator, left_node, result_type);
		mlir::Value right = emit_as(generator, right_node, result_type);
		return value(arithmetic(generator, op, left, right, result_type, node), result_type);
	}

	// cast[T](x), bit_cast[T](x), auto_cast(x), then anything after it.
	static Emitted emit_cast(Generator& generator, ast::Node* node) {
		// (x).member and the like: x as it is, then the chain
		if (TokenType::SYM_LPAREN == node->value.type) {
			return emit_steps(generator, node, 1, emit_expression(generator, node->children[0], nullptr));
		}
		const bool automatic = TokenType::KEYWORD_AUTO_CAST == node->value.type;
		ast::Node* value_node = node->children[automatic ? 0 : 1];
		const size_t rest = automatic ? 1 : 2;
		const CheckedNode* head = head_of(generator, node);
		TypeInfo* target = head != nullptr ? head->type : nullptr;
		if (target == nullptr) {
			unsupported(generator, node, "this cast wasn't checked");
			return Emitted{};
		}
		const CheckedNode* found = checked(generator, value_node);
		mlir::Value result;
		if (found != nullptr && is_untyped(found->kind) && takes_untyped(found->kind, target)) {
			result = emit_as(generator, value_node, target);
		}
		else {
			Emitted source = emit_expression(generator, value_node, nullptr);
			mlir::Value v = value_of(generator, source);
			if (TokenType::KEYWORD_BIT_CAST == node->value.type) {
				mlir::Value slot = make_slot(generator, source.type->size >= target->size ? source.type : target);
				store(generator, v, slot);
				result = load(generator, target, slot);
			}
			else {
				result = convert(generator, v, source.type, target);
			}
		}
		return emit_steps(generator, node, rest, value(result, target));
	}

	// A struct member's default value (StructMember::has_value), a constant.
	static mlir::Value default_of(Generator& generator, const StructMember& member) {
		mlir::Type type = llvm_type(generator, member.member_type);
		if (StructMember::Default::TEXT == member.default_kind) {
			return string_value(generator, member.default_text, member.member_type);
		}
		if (StructMember::Default::FLOAT == member.default_kind && mlir::isa<mlir::FloatType>(type)) {
			llvm::APFloat number(member.default_float);
			bool lost = false;
			number.convert(llvm::cast<mlir::FloatType>(type).getFloatSemantics(), llvm::APFloat::rmNearestTiesToEven, &lost);
			return LLVM::ConstantOp::create(generator.builder, generator.loc, type, number);
		}
		// A function's address, or a constant's value, as the field's type
		if (StructMember::Default::DECLARATION == member.default_kind && member.default_declaration != nullptr) {
			Declaration* declaration = member.default_declaration;
			if (DeclarationKind::FUNCTION == declaration->kind) {
				return function_value(generator, declaration);
			}
			FunctionState default_state;
			default_state.declaration = generator.state != nullptr ? generator.state->declaration : nullptr;
			default_state.context = generator.state != nullptr ? generator.state->context : mlir::Value();
			default_state.entry = generator.state != nullptr ? generator.state->entry : nullptr;
			default_state.field_default = &member;
			FunctionState* outer = generator.state;
			generator.state = &default_state;
			mlir::Value result = emit_constant_value(generator, declaration, member.member_type, nullptr);
			generator.state = outer;
			return result;
		}
		// Anything else, like 1.0 / 60.0 or f32.[8, 8], as checking found it where the struct's declared
		if (StructMember::Default::EXPRESSION == member.default_kind && member.default_checked != nullptr) {
			FunctionState default_state;
			default_state.checked = member.default_checked.get();
			default_state.context = generator.state != nullptr ? generator.state->context : mlir::Value();
			default_state.entry = generator.state != nullptr ? generator.state->entry : nullptr;
			default_state.field_default = &member;
			FunctionState* outer = generator.state;
			generator.state = &default_state;
			mlir::Value result = emit_as(generator, member.default_expression, member.member_type);
			generator.state = outer;
			return result;
		}
		if (!member.default_member.empty() && is_variant(member.member_type, TypeInfoVariant::ENUM)) {
			return constant_int(generator, type, enum_value(member.member_type, intern(member.default_member)));
		}
		if (is_float(member.member_type)) {
			return LLVM::ConstantOp::create(generator.builder, generator.loc, type,
				generator.builder.getFloatAttr(type, static_cast<double>(member.default_integer)));
		}
		if (!type.isIntOrIndex()) {
			unsupported(generator, nullptr, std::format("{}'s default value can't be generated yet", text_of(member.name)));
			return zero_of(generator, type);
		}
		return constant_int(generator, type, member.default_integer);
	}

	/*
	 * A struct's starting value where it isn't given one: zero, but for its members' defaults, and
	 * theirs in turn, in a struct a member holds (docs/types.md, Structs).
	 */
	static void store_defaults(Generator& generator, TypeInfo* type, mlir::Value address) {
		store_zero(generator, type, address);
		if (!has_defaults(type)) {
			return;
		}
		if (is_variant(type, TypeInfoVariant::ARRAY)) {
			// Each element's, counting through them
			auto array = static_cast<TypeInfoArray const*>(base(type));
			TypeInfo* element = array->element_type;
			mlir::Value index = make_slot(generator, BUILTIN_usize);
			store(generator, constant_int(generator, usize_type(generator), 0), index);
			emit_loop(generator, true, [&]() {
				mlir::Value at = load(generator, BUILTIN_usize, index);
				mlir::Value done = LLVM::ICmpOp::create(generator.builder, generator.loc, LLVM::ICmpPredicate::uge, at,
					constant_int(generator, usize_type(generator), static_cast<int64_t>(array->count)));
				emit_if(generator, done, [&]() {
					emit_break(generator, 1);
					return true;
				}, nullptr);
				store_defaults(generator, element, element_address(generator, address, element, at));
				store(generator, LLVM::AddOp::create(generator.builder, generator.loc, at, constant_int(generator, usize_type(generator), 1)),
					index);
				return false;
			});
			return;
		}
		/*
		 * Each member where it is, by its own offset: one included with using, named or not, and an anonymous struct,
		 * hold their own members' defaults like any other struct a member holds
		 */
		auto structure = static_cast<TypeInfoStruct const*>(base(type));
		for (const StructMember& member : structure->members) {
			if (member.has_value) {
				store(generator, default_of(generator, member), offset_address(generator, address, member.offset));
			}
			else if (has_defaults(member.member_type)) {
				store_defaults(generator, member.member_type, offset_address(generator, address, member.offset));
			}
		}
	}

	static Emitted emit_union_constant(Generator& generator, ast::Node* node, TypeInfo* type, const std::vector<ast::Node*>& elements);

	/*
	 * The same as a constant's value, which has no memory to store them in: its parts may have shapes of their own
	 * (insert_shaped).
	 */
	static mlir::Value constant_defaults(Generator& generator, TypeInfo* type) {
		mlir::Value result = zero_of(generator, llvm_type(generator, type));
		if (!has_defaults(type)) {
			return result;
		}
		if (is_variant(type, TypeInfoVariant::ARRAY)) {
			auto array = static_cast<TypeInfoArray const*>(base(type));
			if (array->count == 0) {
				return result;
			}
			mlir::Value element = constant_defaults(generator, array->element_type);
			if (element.getType() != llvm_type(generator, array->element_type)) {
				result = zero_of(generator, packed(generator, std::vector<mlir::Type>(array->count, element.getType())));
			}
			for (size_t i = 0; i < array->count; ++i) {
				result = insert(generator, result, element, { static_cast<int64_t>(i) });
			}
			return result;
		}
		auto structure = static_cast<TypeInfoStruct const*>(base(type));
		if (structure->is_union) {
			return emit_union_constant(generator, nullptr, type, {}).value;
		}
		const std::vector<int64_t> indices = generator.member_elements[structure];
		for (size_t i = 0; i < structure->members.size(); ++i) {
			const StructMember& member = structure->members[i];
			if (indices[i] >= 0 && (member.has_value || has_defaults(member.member_type))) {
				result = insert_shaped(generator, result, member.has_value ? default_of(generator, member)
					: constant_defaults(generator, member.member_type), indices[i]);
			}
		}
		return result;
	}

	/*
	 * A value's bytes, little-endian, each an i8 at its offset in bytes from at, for a constant that has no memory to
	 * store it in, like a #union struct's literal: numbers by shifting, aggregates part by part, which LLVM folds into
	 * constants. False for what has no bytes known before it's linked, like a pointer.
	 */
	static bool value_bytes(Generator& generator, mlir::Value value, TypeInfo const* type, size_t at, std::vector<mlir::Value>& bytes) {
		type = base(type);
		const TypeInfoVariant variant = type->variant;
		if (TypeInfoVariant::INTEGER == variant || TypeInfoVariant::CHAR == variant || TypeInfoVariant::ENUM == variant
			|| TypeInfoVariant::BOOLEAN == variant || TypeInfoVariant::FLOAT == variant) {
			mlir::Type wide = integer_type(generator, type->size);
			mlir::Value bits = value;
			if (TypeInfoVariant::FLOAT == variant) {
				bits = LLVM::BitcastOp::create(generator.builder, generator.loc, wide, value);
			}
			else if (value.getType().getIntOrFloatBitWidth() < type->size * 8) {
				bits = LLVM::ZExtOp::create(generator.builder, generator.loc, wide, value);
			}
			for (size_t k = 0; k < type->size; ++k) {
				mlir::Value shifted = k == 0 ? bits : static_cast<mlir::Value>(LLVM::LShrOp::create(generator.builder, generator.loc, bits,
					constant_int(generator, wide, static_cast<int64_t>(8 * k))));
				bytes[at + k] = type->size == 1 ? shifted
					: static_cast<mlir::Value>(LLVM::TruncOp::create(generator.builder, generator.loc, integer_type(generator, 1), shifted));
			}
			return true;
		}
		if (TypeInfoVariant::STRUCT == variant) {
			auto structure = static_cast<TypeInfoStruct const*>(type);
			if (structure->is_union) {
				// Each of its integer pieces' bytes (piece_layout)
				const std::vector<std::pair<size_t, size_t>> pieces = piece_layout(type->size);
				for (size_t i = 0; i < pieces.size(); ++i) {
					const auto [offset, width] = pieces[i];
					mlir::Value piece = extract(generator, value, static_cast<int64_t>(i));
					for (size_t k = 0; k < width; ++k) {
						mlir::Value shifted = k == 0 ? piece : static_cast<mlir::Value>(LLVM::LShrOp::create(generator.builder, generator.loc,
							piece, constant_int(generator, piece.getType(), static_cast<int64_t>(8 * k))));
						bytes[at + offset + k] = width == 1 ? shifted
							: static_cast<mlir::Value>(LLVM::TruncOp::create(generator.builder, generator.loc, integer_type(generator, 1), shifted));
					}
				}
				return true;
			}
			llvm_type(generator, structure);
			const std::vector<int64_t> elements = generator.member_elements[structure];
			for (size_t i = 0; i < structure->members.size(); ++i) {
				const StructMember& member = structure->members[i];
				if (!value_bytes(generator, extract(generator, value, elements[i]), member.member_type, at + member.offset, bytes)) {
					return false;
				}
			}
			return true;
		}
		if (TypeInfoVariant::ARRAY == variant && ArrayType::STATIC == static_cast<TypeInfoArray const*>(type)->array_type) {
			auto array = static_cast<TypeInfoArray const*>(type);
			for (size_t i = 0; i < array->count; ++i) {
				if (!value_bytes(generator, extract(generator, value, static_cast<int64_t>(i)), array->element_type,
					at + i * array->element_type->size, bytes)) {
					return false;
				}
			}
			return true;
		}
		return false;
	}

	/*
	 * A constant #union struct's literal: its bytes, zero but for what's given, each value written where its member
	 * is, in order, so a later one overwrites what it overlaps, as in a function. Its defaults when nothing is given.
	 */
	static Emitted emit_union_constant(Generator& generator, ast::Node* node, TypeInfo* type, const std::vector<ast::Node*>& elements) {
		auto structure = static_cast<TypeInfoStruct const*>(base(type));
		std::vector<mlir::Value> bytes(type->size);
		size_t position = 0;
		const auto write = [&](ast::Node* where, mlir::Value part, TypeInfo* member_type, size_t offset) {
			if (!value_bytes(generator, part, member_type, offset, bytes)) {
				unsupported(generator, where, std::format("a constant #union struct's {} member can't be generated yet",
					to_string(member_type)));
			}
		};
		for (ast::Node* element : elements) {
			const bool named = ast::NodeType::BINARY_OPERATOR == element->node_type && is_assign(element)
				&& element->children.size() == 2;
			size_t offset = 0;
			TypeInfo* member_type = nullptr;
			std::vector<int64_t> path;
			if (named) {
				find_member(generator, structure, element->children[0]->value.value, offset, member_type, path);
			}
			else {
				offset = structure->members[position].offset;
				member_type = structure->members[position].member_type;
				++position;
			}
			write(element, emit_as(generator, named ? element->children[1] : element, member_type), member_type, offset);
		}
		if (elements.empty()) {
			for (const StructMember& member : structure->members) {
				if (member.has_value) {
					write(node, default_of(generator, member), member.member_type, member.offset);
				}
				else if (has_defaults(member.member_type)) {
					write(node, constant_defaults(generator, member.member_type), member.member_type, member.offset);
				}
			}
		}
		// Each integer piece (piece_layout) put together from its bytes, the first the lowest
		mlir::Value result = zero_of(generator, llvm_type(generator, type));
		const std::vector<std::pair<size_t, size_t>> pieces = piece_layout(type->size);
		for (size_t i = 0; i < pieces.size(); ++i) {
			const auto [offset, width] = pieces[i];
			mlir::Type piece_type = integer_type(generator, width);
			mlir::Value piece;
			for (size_t k = 0; k < width; ++k) {
				mlir::Value byte = bytes[offset + k];
				if (byte == nullptr) {
					continue;
				}
				mlir::Value part = width == 1 ? byte : static_cast<mlir::Value>(LLVM::ZExtOp::create(generator.builder, generator.loc, piece_type, byte));
				if (k > 0) {
					part = LLVM::ShlOp::create(generator.builder, generator.loc, part, constant_int(generator, piece_type, static_cast<int64_t>(8 * k)));
				}
				piece = piece ? static_cast<mlir::Value>(LLVM::OrOp::create(generator.builder, generator.loc, piece, part)) : part;
			}
			if (piece) {
				result = insert(generator, result, piece, { static_cast<int64_t>(i) });
			}
		}
		return value(result, type);
	}

	// Type.{values} or Type.{name = value}: built as a value, part by part.
	static Emitted emit_struct_literal(Generator& generator, ast::Node* node, TypeInfo* type) {
		// .{} as a fixed array: all its elements zero
		if (is_variant(type, TypeInfoVariant::ARRAY)) {
			return value(zero_of(generator, llvm_type(generator, type)), type);
		}
		// A matrix's elements, written row by row and stored column by column (docs/types.md, Matrices)
		if (is_variant(type, TypeInfoVariant::MATRIX)) {
			auto matrix = static_cast<TypeInfoMatrix const*>(base(type));
			mlir::Value elements = zero_of(generator, llvm_type(generator, type));
			for (ast::Node* child : node->children) {
				if (ast::NodeType::LIST != child->node_type) {
					continue;
				}
				for (size_t i = 0; i < child->children.size() && i < matrix->rows * matrix->columns; ++i) {
					const size_t row = i / matrix->columns;
					const size_t column = i % matrix->columns;
					elements = insert(generator, elements, emit_as(generator, child->children[i], matrix->element_type),
						{ static_cast<int64_t>(column * matrix->rows + row) });
				}
			}
			return value(elements, type);
		}
		// A vector's lanes, in order
		if (is_variant(type, TypeInfoVariant::VECTOR)) {
			auto vector = static_cast<TypeInfoVector const*>(base(type));
			mlir::Type vector_type = llvm_type(generator, type);
			mlir::Value lanes = zero_of(generator, vector_type);
			for (ast::Node* child : node->children) {
				if (ast::NodeType::LIST != child->node_type) {
					continue;
				}
				for (size_t i = 0; i < child->children.size(); ++i) {
					mlir::Value lane = as_lane(generator, emit_as(generator, child->children[i], vector->element_type), vector_type);
					lanes = LLVM::InsertElementOp::create(generator.builder, generator.loc, lanes, lane,
						LLVM::ConstantOp::create(generator.builder, generator.loc, generator.builder.getI32Type(), static_cast<int64_t>(i)));
				}
			}
			return value(lanes, type);
		}
		auto structure = static_cast<TypeInfoStruct const*>(base(type));
		mlir::Value result = zero_of(generator, llvm_type(generator, type));
		std::vector<ast::Node*> elements;
		for (ast::Node* child : node->children) {
			if (ast::NodeType::LIST == child->node_type) {
				elements.assign(child->children.begin(), child->children.end());
			}
		}
		if (structure->is_union && !in_function(generator)) {
			return emit_union_constant(generator, node, type, elements);
		}
		std::set<std::string> given;
		size_t position = 0;
		/*
		 * A #union struct's members overlap, so it has no LLVM element for each: built in memory instead, zeroed,
		 * each value stored where its member is, in order, so a later one overwrites what it overlaps
		 */
		const bool overlapping = structure->is_union && in_function(generator);
		mlir::Value slot;
		if (overlapping) {
			slot = make_slot(generator, type);
			store_zero(generator, type, slot);
		}
		/*
		 * A member left out that holds defaults of its own, a struct or a static array of them, included with using
		 * or not, starts with those, before what's given, which may set some of them, like Plain.{a = 1} for a
		 * using Base whose a has a default. Made in memory in a function's body, and part by part in a constant.
		 */
		{
			std::set<std::string> named_here;
			size_t counted = 0;
			for (ast::Node* element : elements) {
				if (ast::NodeType::BINARY_OPERATOR == element->node_type && is_assign(element) && element->children.size() == 2) {
					named_here.insert(text_of(element->children[0]->value.value));
				}
				else if (counted < structure->members.size()) {
					named_here.insert(text_of(structure->members[counted++].name));
				}
			}
			llvm_type(generator, structure);
			for (size_t i = 0; i < structure->members.size(); ++i) {
				const StructMember& member = structure->members[i];
				if (member.has_value || !has_defaults(member.member_type)
					|| (member.name != nullptr && named_here.contains(text_of(member.name)))) {
					continue;
				}
				if (overlapping) {
					if (elements.empty()) {
						store_defaults(generator, member.member_type, offset_address(generator, slot, member.offset));
					}
					continue;
				}
				const int64_t index = generator.member_elements[structure][i];
				if (index < 0) {
					continue;
				}
				if (!in_function(generator)) {
					result = insert_shaped(generator, result, constant_defaults(generator, member.member_type), index);
					continue;
				}
				mlir::Value made = make_slot(generator, member.member_type);
				store_defaults(generator, member.member_type, made);
				result = insert_shaped(generator, result, load(generator, member.member_type, made), index);
			}
		}
		for (ast::Node* element : elements) {
			const bool named = ast::NodeType::BINARY_OPERATOR == element->node_type && is_assign(element)
				&& element->children.size() == 2;
			size_t offset = 0;
			TypeInfo* member_type = nullptr;
			std::vector<int64_t> path;
			if (named) {
				find_member(generator, structure, element->children[0]->value.value, offset, member_type, path);
				given.insert(text_of(element->children[0]->value.value));
			}
			else {
				// In order: the member at this position, which may have no name
				llvm_type(generator, structure);
				path.push_back(generator.member_elements[structure][position]);
				member_type = structure->members[position].member_type;
				given.insert(text_of(structure->members[position].name));
				++position;
			}
			if (overlapping) {
				store(generator, emit_as(generator, named ? element->children[1] : element, member_type),
					offset_address(generator, slot, offset));
				continue;
			}
			if (std::find(path.begin(), path.end(), -1) != path.end()) {
				unsupported(generator, element, "a constant #union struct's literal can't be generated yet");
				continue;
			}
			mlir::Value part = emit_as(generator, named ? element->children[1] : element, member_type);
			result = in_function(generator) && path.size() > 1 ? insert(generator, result, part, path)
				: insert_shaped(generator, result, part, path);
		}
		// The others have their defaults, or zero
		for (const StructMember& member : structure->members) {
			if (member.has_value && !given.contains(text_of(member.name))) {
				size_t offset = 0;
				TypeInfo* member_type = nullptr;
				std::vector<int64_t> path;
				find_member(generator, structure, member.name, offset, member_type, path);
				// The members given overlap the rest: their defaults would overwrite them
				if (overlapping) {
					if (given.empty()) {
						store(generator, default_of(generator, member), offset_address(generator, slot, offset));
					}
					continue;
				}
				if (std::find(path.begin(), path.end(), -1) != path.end()) {
					unsupported(generator, node, "a constant #union struct's defaults can't be generated yet");
					continue;
				}
				mlir::Value part = default_of(generator, member);
				result = in_function(generator) && path.size() > 1 ? insert(generator, result, part, path)
					: insert_shaped(generator, result, part, path);
			}
		}
		if (overlapping) {
			return location(slot, type);
		}
		return value(result, type);
	}

	// Type.[values]: a static array of them.
	// memcmp, which lower_to_llvm defines (define_memory_functions), declared for a call.
	static LLVM::LLVMFuncOp memcmp_function(Generator& generator) {
		LLVM::LLVMFuncOp function = generator.module.lookupSymbol<LLVM::LLVMFuncOp>("memcmp");
		if (!function) {
			mlir::OpBuilder::InsertionGuard guard(generator.builder);
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			function = LLVM::LLVMFuncOp::create(generator.builder, generator.loc, "memcmp",
				LLVM::LLVMFunctionType::get(integer_type(generator, 4),
					{ pointer_type(generator), pointer_type(generator), usize_type(generator) }));
		}
		return function;
	}

	// The value of the target's member of OS's enum (compiler.OperatingSystem) or TARGET_ARCH's, named as #if names them.
	static std::optional<uint64_t> target_member(Generator& generator, InternedString name, TypeInfo const* type) {
		auto enumeration = static_cast<TypeInfoEnum const*>(base(type));
		if (enumeration == nullptr || TypeInfoVariant::ENUM != enumeration->variant) {
			return std::nullopt;
		}
		std::string member;
		if (is_text(name, "OS")) {
			switch (generator.options->os) {
				case OSType::Win32: member = "Windows"; break;
				case OSType::Linux: member = "Linux"; break;
				case OSType::Darwin:
				case OSType::MacOSX: member = "Mac"; break;
				case OSType::UEFI: member = "UEFI"; break;
				case OSType::SlopOS: member = "SlopOS"; break;
				case OSType::UnknownOS:
				case OSType::FreeBSD:
				case OSType::NetBSD:
				case OSType::OpenBSD: member = "None"; break;
			}
		}
		else {
			switch (generator.options->architecture) {
				case ArchType::arm: member = "arm"; break;
				case ArchType::aarch64:
				case ArchType::aarch64_32: member = "arm64"; break;
				case ArchType::riscv64: member = "riscv64"; break;
				case ArchType::x86: member = "x86"; break;
				case ArchType::x86_64: member = "x86_64"; break;
			}
		}
		for (size_t i = 0; i < enumeration->members.size() && i < enumeration->values.size(); ++i) {
			if (enumeration->members[i] != nullptr && std::string_view(*enumeration->members[i]) == member) {
				return enumeration->values[i];
			}
		}
		return std::nullopt;
	}

	/*
	 * Whether two strings have the same bytes, as an i1: the same count, and memcmp over it. When
	 * the counts differ, memcmp compares no bytes, so it never reads past the shorter one.
	 */
	static mlir::Value strings_equal(Generator& generator, mlir::Value left, mlir::Value right) {
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		mlir::Value left_count = extract(generator, left, 0);
		mlir::Value same_count = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, left_count, extract(generator, right, 0));
		mlir::Value count = LLVM::SelectOp::create(b, l, same_count, left_count, constant_int(generator, usize_type(generator), 0));
		auto difference = LLVM::CallOp::create(b, l, memcmp_function(generator),
			mlir::ValueRange{ extract(generator, left, 1), extract(generator, right, 1), count });
		mlir::Value same_bytes = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, difference.getResult(),
			constant_int(generator, integer_type(generator, 4), 0));
		return LLVM::AndOp::create(b, l, same_count, same_bytes);
	}

	// Whether a type's values are equal exactly when their bytes are: integers, booleans, characters, enums, pointers.
	static bool equal_by_bytes(TypeInfo const* type) {
		const TypeInfoVariant variant = base(type)->variant;
		return TypeInfoVariant::INTEGER == variant || TypeInfoVariant::BOOLEAN == variant || TypeInfoVariant::CHAR == variant
			|| TypeInfoVariant::ENUM == variant || TypeInfoVariant::POINTER == variant;
	}

	/*
	 * Whether the values of type at left and right are equal, as an i1 (docs/types.md, Equality): a fixed array's
	 * elements, by memcmp where their bytes say, otherwise one at a time; a struct's members, its padding not; a tagged
	 * union's variant, then that variant's values; a string's bytes; anything else as == compares it.
	 */
	static mlir::Value values_equal(Generator& generator, mlir::Value left, mlir::Value right, TypeInfo const* type) {
		mlir::OpBuilder& b = generator.builder;
		const mlir::Location l = generator.loc;
		TypeInfo const* t = base(type);
		// Every element, as floats compare: -0 equals +0, and a NaN nothing
		if (TypeInfoVariant::MATRIX == t->variant) {
			auto matrix = static_cast<TypeInfoMatrix const*>(t);
			mlir::Value result = boolean(generator, true);
			for (size_t i = 0; i < matrix->rows * matrix->columns; ++i) {
				mlir::Value index = constant_int(generator, usize_type(generator), static_cast<int64_t>(i));
				mlir::Value same = values_equal(generator, element_address(generator, left, matrix->element_type, index),
					element_address(generator, right, matrix->element_type, index), matrix->element_type);
				result = LLVM::AndOp::create(b, l, result, same);
			}
			return result;
		}
		if (TypeInfoVariant::ARRAY == t->variant) {
			auto array = static_cast<TypeInfoArray const*>(t);
			TypeInfo const* element = array->element_type;
			if (equal_by_bytes(element)) {
				mlir::Value bytes = constant_int(generator, usize_type(generator), static_cast<int64_t>(array->count * base(element)->size));
				auto difference = LLVM::CallOp::create(b, l, memcmp_function(generator), mlir::ValueRange{ left, right, bytes });
				return LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, difference.getResult(), constant_int(generator, integer_type(generator, 4), 0));
			}
			mlir::Value result = make_slot(generator, BUILTIN_bool);
			store(generator, boolean(generator, true), result);
			mlir::Value index = make_slot(generator, BUILTIN_usize);
			store(generator, constant_int(generator, usize_type(generator), 0), index);
			emit_loop(generator, true, [&]() {
				mlir::Value at = load(generator, BUILTIN_usize, index);
				mlir::Value done = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::uge, at,
					constant_int(generator, usize_type(generator), static_cast<int64_t>(array->count)));
				emit_if(generator, done, [&]() {
					emit_break(generator, 1);
					return true;
				}, nullptr);
				mlir::Value same = values_equal(generator, element_address(generator, left, element, at), element_address(generator, right, element, at), element);
				emit_if(generator, negate(generator, same), [&]() {
					store(generator, boolean(generator, false), result);
					emit_break(generator, 1);
					return true;
				}, nullptr);
				store(generator, LLVM::AddOp::create(b, l, at, constant_int(generator, usize_type(generator), 1)), index);
				return false;
			});
			return load(generator, BUILTIN_bool, result);
		}
		if (TypeInfoVariant::STRUCT == t->variant) {
			mlir::Value result = boolean(generator, true);
			for (const StructMember& member : static_cast<TypeInfoStruct const*>(t)->members) {
				mlir::Value same = values_equal(generator, offset_address(generator, left, member.offset), offset_address(generator, right, member.offset),
					member.member_type);
				result = LLVM::AndOp::create(b, l, result, same);
			}
			return result;
		}
		if (TypeInfoVariant::UNION == t->variant) {
			auto union_type = static_cast<TypeInfoUnion const*>(t);
			// An optional pointer is the pointer, null for None
			if (union_type->null_is_none) {
				mlir::Value left_pointer = LLVM::LoadOp::create(b, l, pointer_type(generator), left);
				mlir::Value right_pointer = LLVM::LoadOp::create(b, l, pointer_type(generator), right);
				return LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, left_pointer, right_pointer);
			}
			mlir::Value result = make_slot(generator, BUILTIN_bool);
			mlir::Value left_tag = union_tag(generator, left, type);
			mlir::Value same_tag = LLVM::ICmpOp::create(b, l, LLVM::ICmpPredicate::eq, left_tag, union_tag(generator, right, type));
			store(generator, same_tag, result);
			emit_if(generator, same_tag, [&]() {
				for (size_t v = 0; v < union_type->variants.size(); ++v) {
					const UnionVariant& variant = union_type->variants[v];
					if (variant.types.empty()) {
						continue;
					}
					emit_if(generator, tag_is(generator, left, type, v, true), [&]() {
						mlir::Value same = boolean(generator, true);
						for (size_t k = 0; k < variant.types.size(); ++k) {
							const size_t offset = k < variant.offsets.size() ? variant.offsets[k] : 0;
							same = LLVM::AndOp::create(b, l, same, values_equal(generator, offset_address(generator, left, offset),
								offset_address(generator, right, offset), variant.types[k]));
						}
						store(generator, same, result);
						return false;
					}, nullptr);
				}
				return false;
			}, nullptr);
			return load(generator, BUILTIN_bool, result);
		}
		if (TypeInfoVariant::STRING == t->variant && !static_cast<TypeInfoString const*>(t)->is_raw) {
			return strings_equal(generator, load(generator, type, left), load(generator, type, right));
		}
		return compare(generator, TokenType::OPERATOR_EQUAL, load(generator, type, left), load(generator, type, right), type);
	}

	/*
	 * Integer elements that are all constants as one dense constant, or null if they aren't. The
	 * elements' own constants are erased either way, since nothing uses them: a long table, like a
	 * font, would otherwise be one insertvalue per element for LLVM to fold.
	 */
	static mlir::Value dense_integer_array(Generator& generator, mlir::Type array_type, mlir::Type element_type,
		const std::vector<mlir::Value>& elements) {

		auto integer = mlir::dyn_cast<mlir::IntegerType>(element_type);
		std::vector<llvm::APInt> numbers;
		bool dense = integer != nullptr;
		for (const mlir::Value& element : elements) {
			auto constant = dense ? element.getDefiningOp<LLVM::ConstantOp>() : LLVM::ConstantOp();
			auto attribute = constant ? mlir::dyn_cast<mlir::IntegerAttr>(constant.getValue()) : mlir::IntegerAttr();
			if (!attribute || attribute.getType() != element_type) {
				dense = false;
				break;
			}
			numbers.push_back(attribute.getValue());
		}
		if (!dense) {
			return mlir::Value();
		}
		auto tensor = mlir::RankedTensorType::get({ static_cast<int64_t>(numbers.size()) }, integer);
		mlir::Value result = LLVM::ConstantOp::create(generator.builder, generator.loc, array_type,
			mlir::DenseElementsAttr::get(tensor, numbers));
		for (const mlir::Value& element : elements) {
			if (element.use_empty()) {
				element.getDefiningOp()->erase();
			}
		}
		return result;
	}

	static Emitted emit_array_literal(Generator& generator, ast::Node* node, TypeInfo* type) {
		auto array = static_cast<TypeInfoArray const*>(base(type));
		std::vector<mlir::Value> elements;
		for (ast::Node* child : node->children) {
			if (ast::NodeType::LIST != child->node_type) {
				continue;
			}
			for (ast::Node* element : child->children) {
				elements.push_back(emit_as(generator, element, array->element_type));
			}
		}
		mlir::Type array_type = llvm_type(generator, type);
		if (!elements.empty() && ArrayType::STATIC == array->array_type
			&& static_cast<size_t>(array->count) == elements.size()) {
			mlir::Value dense = dense_integer_array(generator, array_type, llvm_type(generator, array->element_type), elements);
			if (dense) {
				return value(dense, type);
			}
		}
		/*
		 * A constant's elements may have shapes of their own, like a union's variants (make_variant): then it's a
		 * packed struct of them, laid out as the array is (insert_shaped)
		 */
		std::vector<mlir::Type> shapes = element_types(array_type);
		bool shaped = false;
		for (size_t i = 0; i < elements.size() && i < shapes.size(); ++i) {
			if (shapes[i] != elements[i].getType()) {
				shapes[i] = elements[i].getType();
				shaped = true;
			}
		}
		mlir::Value result = zero_of(generator, shaped ? packed(generator, shapes) : array_type);
		for (size_t i = 0; i < elements.size(); ++i) {
			result = insert(generator, result, elements[i], { static_cast<int64_t>(i) });
		}
		return value(result, type);
	}

	/*
	 * #file_data(path): the file's bytes, as one dense constant. The checker made its type from the
	 * file's size; if the file changed size since, it's reported rather than cut short or padded.
	 */
	static mlir::Value emit_file_data(Generator& generator, ast::Node* node, TypeInfo* type) {
		const std::filesystem::path path = file_data_path(current_file(generator), node);
		note_file_use(path.string(), FileUse::READ);
		std::ifstream file(path, std::ios::binary);
		std::vector<char> bytes((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
		auto array = static_cast<TypeInfoArray const*>(base(type));
		if (!file || bytes.size() != array->count) {
			unsupported(generator, node, std::format("{} changed while it was compiled", path.string()));
			return zero_of(generator, llvm_type(generator, type));
		}
		auto tensor = mlir::RankedTensorType::get({ static_cast<int64_t>(bytes.size()) }, generator.builder.getI8Type());
		auto data = mlir::DenseElementsAttr::getFromRawBuffer(tensor, llvm::ArrayRef<char>(bytes.data(), bytes.size()));
		return LLVM::ConstantOp::create(generator.builder, generator.loc, llvm_type(generator, type), data);
	}

	// .Name or .Name(values): an enum's member, or a union's variant.
	static Emitted emit_enum_shorthand(Generator& generator, ast::Node* node, const CheckedNode* found, TypeInfo* type) {
		if (found == nullptr || type == nullptr) {
			unsupported(generator, node, "this wasn't checked");
			return Emitted{};
		}
		if (is_variant(type, TypeInfoVariant::ENUM)) {
			return value(constant_int(generator, llvm_type(generator, type), enum_value(type, node->value.value)), type);
		}
		const UnionVariant& variant = static_cast<TypeInfoUnion const*>(base(type))->variants[found->variant];
		std::vector<mlir::Value> values;
		bool called = false;
		for (ast::Node* child : node->children) {
			if (ast::NodeType::PAREN_GROUP == child->node_type) {
				called = true;
			}
			else if (called && values.size() < variant.types.size()) {
				values.push_back(emit_as(generator, child, variant.types[values.size()]));
			}
		}
		return value(make_variant(generator, type, found->variant, values, variant.types), type);
	}

	// An if's else: its block, or the if after it.
	static ast::Node* else_of(ast::Node* if_node) {
		ast::Node* otherwise = if_node->children.size() > 2 ? if_node->children[2] : nullptr;
		if (otherwise != nullptr && ast::NodeType::ELSE == otherwise->node_type && !otherwise->children.empty()) {
			otherwise = otherwise->children[0];
		}
		return otherwise;
	}

	// if as a value: each branch's block ends with its value.
	static void emit_if_value(Generator& generator, ast::Node* node, mlir::Value slot, TypeInfo* type) {
		ast::Node* otherwise = else_of(node);
		emit_if(generator, emit_condition(generator, node->children[0]), [&]() {
			return emit_block(generator, node->children[1], slot, type);
		}, otherwise == nullptr ? std::function<bool()>() : [&]() {
			if (ast::NodeType::IF == otherwise->node_type) {
				emit_if_value(generator, otherwise, slot, type);
				return false;
			}
			return emit_block(generator, otherwise, slot, type);
		});
	}

	static Emitted emit_match(Generator& generator, ast::Node* node, TypeInfo* type, bool as_value);

	static Emitted emit_expression(Generator& generator, ast::Node* node, TypeInfo* expected) {
		const CheckedNode* found = checked(generator, node);
		const ast::NodeType type = node->node_type;
		TypeInfo* result_type = type_at(generator, node, expected);
		// A number as an endian-specific type: made as its native type, then put in its byte order
		if (TypeInfo* native = native_of(result_type); native != result_type
			&& (ast::NodeType::LITERAL == type || (found != nullptr && found->integer_known))) {
			mlir::Value made = ast::NodeType::LITERAL == type ? emit_literal(generator, node, native) : known_integer(generator, *found, native);
			return value(convert(generator, made, native, result_type), result_type);
		}
		if (ast::NodeType::LITERAL == type) {
			return value(emit_literal(generator, node, result_type), result_type);
		}
		// A known integer, like 512 / 4 or a constant's, as one constant, not worked out in a type too small for its parts
		if (found != nullptr && found->integer_known && (is_variant(result_type, TypeInfoVariant::INTEGER) || is_float(result_type))) {
			return value(known_integer(generator, *found, result_type), result_type);
		}
		if (ast::NodeType::IDENTIFIER == type) {
			return emit_postfix(generator, node, expected);
		}
		if (ast::NodeType::PAREN_GROUP == type && node->children.size() == 1) {
			return emit_expression(generator, node->children[0], expected);
		}
		if (ast::NodeType::TYPE == type || ast::NodeType::FUNCTION == type) {
			Emitted result;
			result.kind = ValueKind::TYPE;
			result.type = found != nullptr ? found->type : nullptr;
			return result;
		}
		if (ast::NodeType::UNARY_OPERATOR == type) {
			return emit_unary(generator, node, expected);
		}
		if (ast::NodeType::BINARY_OPERATOR == type) {
			return emit_binary(generator, node, expected);
		}
		if (ast::NodeType::CAST == type) {
			return emit_cast(generator, node);
		}
		if (ast::NodeType::COMPUTE == type) {
			return emit_compute(generator, node);
		}
		if (ast::NodeType::STRUCT_LITERAL == type) {
			return emit_struct_literal(generator, node, result_type);
		}
		if (ast::NodeType::ARRAY_LITERAL == type) {
			return emit_array_literal(generator, node, result_type);
		}
		if (ast::NodeType::ENUM_SHORTHAND == type) {
			return emit_enum_shorthand(generator, node, found, result_type);
		}
		if (ast::NodeType::IF == type) {
			mlir::Value slot = make_slot(generator, result_type);
			emit_if_value(generator, node, slot, result_type);
			return location(slot, result_type);
		}
		if (ast::NodeType::MATCH == type) {
			return emit_match(generator, node, result_type, true);
		}
		if (ast::NodeType::VOID == type) {
			return Emitted{};
		}
		// #source_location, where it's written; #caller_location only gets here as a default the caller filled in
		if (ast::NodeType::DIRECTIVE == type && (is_text(node->value.value, "#source_location")
			|| is_text(node->value.value, "#caller_location"))) {
			return value(caller_location(generator, result_type, node), result_type);
		}
		if (ast::NodeType::DIRECTIVE == type && is_text(node->value.value, "#file_data")) {
			return value(emit_file_data(generator, node, result_type), result_type);
		}
		if (ast::NodeType::DIRECTIVE == type && is_text(node->value.value, "#file_path")) {
			return value(string_value(generator, current_file(generator), BUILTIN_string), BUILTIN_string);
		}
		if (ast::NodeType::DIRECTIVE == type && is_text(node->value.value, "#package_name")) {
			return value(string_value(generator, current_package_name(generator), BUILTIN_string), BUILTIN_string);
		}
		if (ast::NodeType::DIRECTIVE == type && is_text(node->value.value, "#line")) {
			return value(constant_int(generator, integer_type(generator, 4), node->value.line_number), BUILTIN_u32);
		}
		if (ast::NodeType::DIRECTIVE == type && is_text(node->value.value, "#is_compile_time")) {
			return value(boolean(generator, generator.compile_time), BUILTIN_bool);
		}
		if (ast::NodeType::DIRECTIVE == type && is_text(node->value.value, "#code")) {
			return emit_quote(generator, node);
		}
		// #run in an expression: a constant, run once
		if (ast::NodeType::DIRECTIVE == type && is_text(node->value.value, "#run") && !node->children.empty() && result_type != nullptr) {
			const CompileTimeValue* ran = executed_run(generator, node, result_type);
			if (ran == nullptr) {
				return value(zero_of(generator, llvm_type(generator, result_type)), result_type);
			}
			return value(constant_from(generator, result_type, *ran, 0), result_type);
		}
		unsupported(generator, node, std::format("{} can't be generated yet", ast::name_of(type)));
		TypeInfo* placeholder = result_type != nullptr ? result_type : BUILTIN_int;
		return value(zero_of(generator, llvm_type(generator, placeholder)), placeholder);
	}

	// ---------------------------------------------------------------------------------------------
	// match and switch

	static bool is_wildcard(const ast::Node* node) {
		return ast::NodeType::UNDERSCORE == node->node_type;
	}

	// Whether the subject matches one case's value; a variant's values become its locals.
	static mlir::Value case_matches(Generator& generator, ast::Node* pattern, const Emitted& subject, mlir::Value address) {
		if (is_wildcard(pattern)) {
			return boolean(generator, true);
		}
		TypeInfo const* type = base(subject.type);
		const TokenType op = pattern->value.type;
		if (ast::NodeType::BINARY_OPERATOR == pattern->node_type
			&& (TokenType::OPERATOR_RANGE_EXCLUSIVE == op || TokenType::OPERATOR_RANGE_INCLUSIVE == op)) {
			mlir::Value v = load(generator, subject.type, address);
			mlir::Value low = emit_as(generator, pattern->children[0], subject.type);
			mlir::Value high = emit_as(generator, pattern->children[1], subject.type);
			mlir::Value above = compare(generator, TokenType::OPERATOR_GREATER_THAN_OR_EQUAL, v, low, type);
			mlir::Value below = compare(generator, TokenType::OPERATOR_RANGE_INCLUSIVE == op
				? TokenType::OPERATOR_LESS_THAN_OR_EQUAL : TokenType::SYM_LT, v, high, type);
			return LLVM::AndOp::create(generator.builder, generator.loc, above, below);
		}
		if (TypeInfoVariant::UNION == type->variant
			&& (ast::NodeType::IDENTIFIER == pattern->node_type || ast::NodeType::ENUM_SHORTHAND == pattern->node_type)) {
			const size_t index = variant_named(type, std::string_view(*pattern->value.value));
			const UnionVariant& variant = static_cast<TypeInfoUnion const*>(type)->variants[index];
			for (ast::Node* child : pattern->children) {
				if (ast::NodeType::PAREN_GROUP != child->node_type) {
					continue;
				}
				/*
				 * Its values, named: copied out of the subject now, so they keep the values they
				 * matched with when the arm changes what the subject is in, like here.parking = null
				 */
				mlir::Value matches = tag_is(generator, address, type, index, true);
				for (size_t i = 0; i < child->children.size() && i < variant.types.size(); ++i) {
					ast::Node* part = child->children[i];
					if (is_wildcard(part)) {
						continue;
					}
					TypeInfo* held = variant.types[i];
					mlir::Value held_address = offset_address(generator, address, variant.offsets[i]);
					if (ast::NodeType::IDENTIFIER == part->node_type && part->children.empty()) {
						mlir::Value copy = make_slot(generator, held);
						store(generator, load(generator, held, held_address), copy);
						generator.state->slots[part] = copy;
						describe_local(generator, part, held, copy);
						continue;
					}
					/*
					 * A pattern the value must match too, like .NotFound in Error(.NotFound). It's
					 * worked out whatever the tag is, so it may read what another variant left there,
					 * which only loads and compares
					 */
					mlir::Value nested = case_matches(generator, part, location(held_address, held), held_address);
					matches = LLVM::AndOp::create(generator.builder, generator.loc, matches, nested);
				}
				return matches;
			}
			return tag_is(generator, address, type, index, true);
		}
		// A string matches one with the same bytes (docs/control_flow.md, Match and Switch); a cstring is refused when checked
		if (TypeInfoVariant::STRING == type->variant && !static_cast<TypeInfoString const*>(type)->is_raw) {
			return strings_equal(generator, load(generator, subject.type, address), emit_as(generator, pattern, subject.type));
		}
		if (TypeInfoVariant::STRING == type->variant) {
			unsupported(generator, pattern, "a cstring isn't matched");
			return boolean(generator, false);
		}
		mlir::Value v = load(generator, subject.type, address);
		return compare(generator, TokenType::OPERATOR_EQUAL, v, emit_as(generator, pattern, subject.type), type);
	}

	// Whether any of an arm's or case's values match.
	static mlir::Value arm_matches(Generator& generator, ast::Node* arm, const Emitted& subject, mlir::Value address) {
		mlir::Value result;
		for (size_t i = 0; i + 1 < arm->children.size(); ++i) {
			mlir::Value each = case_matches(generator, arm->children[i], subject, address);
			result = result ? static_cast<mlir::Value>(LLVM::OrOp::create(generator.builder, generator.loc, result, each)) : each;
		}
		return result ? result : boolean(generator, true);
	}

	static bool is_assignment(const ast::Node* node);

	// The entries of a match's or switch's lists: its arms or cases.
	static std::vector<ast::Node*> entries_of(ast::Node* node, bool cases) {
		std::vector<ast::Node*> result;
		for (ast::Node* list : node->children) {
			if (ast::NodeType::LIST != list->node_type) {
				continue;
			}
			for (ast::Node* entry : list->children) {
				if (!entry->children.empty() && (!cases || ast::NodeType::SWITCH_CASE == entry->node_type)) {
					result.push_back(entry);
				}
			}
		}
		return result;
	}

	// One arm of a match, and the ones after it in its else.
	static void emit_arms(Generator& generator, const std::vector<ast::Node*>& arms, size_t index, const Emitted& subject,
		mlir::Value address, mlir::Value slot, TypeInfo* type) {

		ast::Node* arm = arms[index];
		emit_if(generator, arm_matches(generator, arm, subject, address), [&]() {
			ast::Node* outcome = arm->children.back();
			const ast::NodeType outcome_type = outcome->node_type;
			if (ast::NodeType::BLOCK == outcome_type) {
				return emit_block(generator, outcome, slot, type);
			}
			if (ast::NodeType::RETURN == outcome_type || ast::NodeType::GIVE == outcome_type || ast::NodeType::BREAK == outcome_type
				|| ast::NodeType::CONTINUE == outcome_type || is_assignment(outcome) || !slot) {
				return emit_statement(generator, outcome);
			}
			Emitted result = emit_expression(generator, outcome, type);
			if (result.never_returns) {
				LLVM::UnreachableOp::create(generator.builder, generator.loc);
				return true;
			}
			store(generator, convert_emitted(generator, result, type), slot);
			return false;
		}, index + 1 == arms.size() ? std::function<bool()>() : [&]() {
			emit_arms(generator, arms, index + 1, subject, address, slot, type);
			return false;
		});
	}

	// match (docs/control_flow.md): the first arm whose values match runs. As a value, it stores its result.
	static Emitted emit_match(Generator& generator, ast::Node* node, TypeInfo* type, bool as_value) {
		Emitted subject = emit_expression(generator, node->children[0], nullptr);
		mlir::Value address = address_of(generator, subject);
		mlir::Value slot = as_value && type != nullptr ? make_slot(generator, type) : mlir::Value();
		const std::vector<ast::Node*> arms = entries_of(node, false);
		if (!arms.empty()) {
			emit_arms(generator, arms, 0, subject, address, slot, type);
		}
		return slot ? location(slot, type) : Emitted{};
	}

	// Whether a #fall_through follows a switch's case, before the next case.
	static bool falls_through(ast::Node* node, ast::Node* entry) {
		for (ast::Node* list : node->children) {
			if (ast::NodeType::LIST != list->node_type) {
				continue;
			}
			for (size_t i = 0; i < list->children.size(); ++i) {
				if (list->children[i] == entry) {
					return i + 1 < list->children.size() && ast::NodeType::DIRECTIVE == list->children[i + 1]->node_type
						&& is_text(list->children[i + 1]->value.value, "#fall_through");
				}
			}
		}
		return false;
	}

	/*
	 * One case of a switch, and the ones after it in its else. A case before a #fall_through sets fell
	 * when it runs, and the next case is tried after it rather than in its else, running when fell is set
	 * whatever its values are.
	 */
	static void emit_cases(Generator& generator, ast::Node* node, const std::vector<ast::Node*>& cases, size_t index,
		const Emitted& subject, mlir::Value address, mlir::Value fell) {

		ast::Node* entry = cases[index];
		const bool falls = falls_through(node, entry) && index + 1 < cases.size();
		mlir::Value condition = arm_matches(generator, entry, subject, address);
		if (index > 0 && falls_through(node, cases[index - 1])) {
			condition = LLVM::OrOp::create(generator.builder, generator.loc, condition, load(generator, BUILTIN_bool, fell));
		}
		emit_if(generator, condition, [&]() {
			const bool ended = emit_block(generator, entry->children.back(), mlir::Value(), nullptr);
			if (falls && !ended) {
				store(generator, boolean(generator, true), fell);
			}
			return ended;
		}, falls || index + 1 == cases.size() ? std::function<bool()>() : [&]() {
			emit_cases(generator, node, cases, index + 1, subject, address, fell);
			return false;
		});
		if (falls) {
			emit_cases(generator, node, cases, index + 1, subject, address, fell);
		}
	}

	// switch: a loop that runs once, so break leaves it; the first case that matches runs.
	static void emit_switch(Generator& generator, ast::Node* node) {
		Emitted subject = emit_expression(generator, node->children[0], nullptr);
		mlir::Value address = address_of(generator, subject);
		const std::vector<ast::Node*> cases = entries_of(node, true);
		mlir::Value fell = make_slot(generator, BUILTIN_bool);
		store(generator, boolean(generator, false), fell);
		emit_loop(generator, false, [&]() {
			if (!cases.empty()) {
				emit_cases(generator, node, cases, 0, subject, address, fell);
			}
			emit_break(generator, 1);
			return true;
		});
	}

	// ---------------------------------------------------------------------------------------------
	// Statements

	static TokenType operator_of_assignment(TokenType op) {
		const std::pair<TokenType, TokenType> pairs[] = {
			{ TokenType::OPERATOR_ASSIGN_ADD, TokenType::OPERATOR_PLUS },
			{ TokenType::OPERATOR_ASSIGN_SUB, TokenType::OPERATOR_MINUS },
			{ TokenType::OPERATOR_ASSIGN_MUL, TokenType::OPERATOR_MULTIPLY },
			{ TokenType::OPERATOR_ASSIGN_DIV, TokenType::OPERATOR_DIVIDE },
			{ TokenType::OPERATOR_ASSIGN_MOD, TokenType::OPERATOR_MODULUS },
			{ TokenType::OPERATOR_ASSIGN_REMAINDER, TokenType::OPERATOR_REMAINDER },
			{ TokenType::OPERATOR_ASSIGN_BITWISE_AND, TokenType::SYM_AMPERSAND },
			{ TokenType::OPERATOR_ASSIGN_BITWISE_OR, TokenType::OPERATOR_BITWISE_OR },
			{ TokenType::OPERATOR_ASSIGN_BITWISE_XOR, TokenType::OPERATOR_BITWISE_XOR },
			{ TokenType::OPERATOR_ASSIGN_LEFT_SHIFT, TokenType::OPERATOR_LEFT_SHIFT },
			{ TokenType::OPERATOR_ASSIGN_RIGHT_SHIFT_ARITHMETIC, TokenType::OPERATOR_RIGHT_SHIFT_ARITHMETIC },
			{ TokenType::OPERATOR_ASSIGN_RIGHT_SHIFT_LOGICAL, TokenType::OPERATOR_RIGHT_SHIFT_LOGICAL },
			{ TokenType::OPERATOR_ASSIGN_AND, TokenType::OPERATOR_AND },
			{ TokenType::OPERATOR_ASSIGN_OR, TokenType::OPERATOR_OR },
		};
		for (const auto& [assignment, operation] : pairs) {
			if (assignment == op) {
				return operation;
			}
		}
		return TokenType::INVALID;
	}

	static bool is_assignment(const ast::Node* node) {
		return ast::NodeType::BINARY_OPERATOR == node->node_type && node->children.size() == 2
			&& (is_assign(node) || TokenType::INVALID != operator_of_assignment(node->value.type));
	}

	// The values of a list, or of one expression, with a call's several results as several; read now.
	static std::vector<Emitted> emit_values(Generator& generator, ast::Node* node, const std::vector<TypeInfo*>& expected) {
		std::vector<ast::Node*> nodes;
		if (ast::NodeType::LIST == node->node_type) {
			nodes.assign(node->children.begin(), node->children.end());
		}
		else {
			nodes.push_back(node);
		}
		std::vector<Emitted> values;
		for (size_t i = 0; i < nodes.size(); ++i) {
			TypeInfo* hint = nodes.size() == 1 && expected.size() == 1 ? expected[0]
				: i < expected.size() && nodes.size() == expected.size() ? expected[i] : nullptr;
			Emitted emitted = emit_expression(generator, nodes[i], hint);
			if (ValueKind::RESULTS == emitted.kind) {
				for (size_t j = 0; j < emitted.results.size(); ++j) {
					values.push_back(value(extract(generator, emitted.value, static_cast<int64_t>(j)), emitted.results[j]));
				}
				continue;
			}
			if (ValueKind::VARIANT == emitted.kind) {
				emitted = value(make_variant(generator, emitted.type, emitted.variant, {}, {}), emitted.type);
			}
			else if (emitted.address && nodes.size() > 1 && !is_array_to_view(emitted.type, hint)) {
				/*
				 * Read before anything is assigned, for a, b = b, a. A single value can't be swapped
				 * with anything, and a view of an array refers to it anyway
				 */
				emitted = value(value_of(generator, emitted), emitted.type);
			}
			values.push_back(emitted);
		}
		return values;
	}

	// a = b, a, b = b, a, and a += b; and v.xy = ..., a swizzle as the list of its elements (docs/types.md, Arrays as Vectors).
	static void emit_assignment(Generator& generator, ast::Node* node) {
		ast::Node* left_node = node->children[0];
		ast::Node* right_node = node->children[1];
		std::vector<ast::Node*> targets;
		if (ast::NodeType::LIST == left_node->node_type) {
			targets.assign(left_node->children.begin(), left_node->children.end());
		}
		else {
			targets.push_back(left_node);
		}
		// A swizzle stored through is its elements, each a target of the element type
		auto swizzle_count = [&](ast::Node* target) -> uint32_t {
			if (generator.state == nullptr || generator.state->checked == nullptr) {
				return 0;
			}
			auto found = generator.state->checked->swizzle_targets.find(target);
			return found != generator.state->checked->swizzle_targets.end() ? found->second : 0;
		};
		std::vector<TypeInfo*> types;
		TypeInfo* spread_from = nullptr;
		for (ast::Node* target : targets) {
			if (is_wildcard(target)) {
				types.push_back(nullptr);
				continue;
			}
			TypeInfo* type = type_at(generator, target, nullptr);
			if (const uint32_t count = swizzle_count(target); count > 0) {
				types.insert(types.end(), count, static_cast<TypeInfoArray const*>(base(type))->element_type);
				if (targets.size() == 1) {
					spread_from = type;
				}
				continue;
			}
			types.push_back(type);
		}
		std::vector<Emitted> values;
		if (is_assignment(right_node)) {
			// Chained, right to left: the right one's targets are the values
			emit_assignment(generator, right_node);
			values = emit_values(generator, right_node->children[0], types);
		}
		else {
			values = emit_values(generator, right_node, types);
		}
		if (values.empty()) {
			return;
		}
		// An array of the swizzle's type, element by element, read whole before any is stored
		if (spread_from != nullptr && values.size() == 1 && values[0].type != nullptr && base(values[0].type) == base(spread_from)
			&& types.size() > 1) {
			mlir::Value whole = value_of(generator, values[0]);
			TypeInfo* element = static_cast<TypeInfoArray const*>(base(spread_from))->element_type;
			values.clear();
			for (size_t i = 0; i < types.size(); ++i) {
				values.push_back(value(extract(generator, whole, static_cast<int64_t>(i)), element));
			}
		}
		// Where each value goes
		struct Place {
			bool skip = false;
			Emitted target;
			ast::Node* node = nullptr;
		};
		std::vector<Place> places;
		for (ast::Node* target : targets) {
			if (is_wildcard(target)) {
				places.push_back(Place{ true, Emitted{}, target });
				continue;
			}
			Emitted emitted = emit_expression(generator, target, nullptr);
			if (swizzle_count(target) > 0 && emitted.swizzle_base) {
				TypeInfo* element = static_cast<TypeInfoArray const*>(base(emitted.type))->element_type;
				for (int64_t index : emitted.swizzle) {
					places.push_back(Place{ false, location(element_address(generator, emitted.swizzle_base, element,
						constant_int(generator, usize_type(generator), index)), element), target });
				}
				continue;
			}
			if (!emitted.address) {
				unsupported(generator, target, "this can't be assigned to");
				places.push_back(Place{ true, Emitted{}, target });
				continue;
			}
			places.push_back(Place{ false, emitted, target });
		}
		const TokenType op = operator_of_assignment(node->value.type);
		for (size_t i = 0; i < places.size(); ++i) {
			const Place& place = places[i];
			if (place.skip) {
				continue;
			}
			const Emitted& given = values.size() == 1 ? values[0] : values[std::min(i, values.size() - 1)];
			const Emitted& target = place.target;
			if (TokenType::INVALID == op) {
				store_emitted(generator, given, target.relative != nullptr ? target.relative : target.type, target.address, place.node);
				continue;
			}
			// A matrix: the operator into a new place, then stored, as a product reads what it's stored over
			if (is_variant(target.type, TypeInfoVariant::MATRIX)) {
				TypeInfo* element = static_cast<TypeInfoMatrix const*>(base(target.type))->element_type;
				const bool whole = given.type != nullptr && (is_variant(given.type, TypeInfoVariant::MATRIX)
					|| is_variant(given.type, TypeInfoVariant::ARRAY));
				mlir::Value operand = whole ? address_of(generator, given) : convert_emitted(generator, given, element);
				mlir::Value made = matrix_operation(generator, op, target.address, target.type, operand, whole ? given.type : element,
					target.type, node);
				store(generator, load(generator, target.type, made), target.address);
				continue;
			}
			// An array of numbers element by element, with an array of its type or a number for every element
			if (TypeInfoArray const* array = arithmetic_array(target.type); array != nullptr) {
				const bool whole = given.type != nullptr && arithmetic_array(given.type) != nullptr;
				mlir::Value operand = whole ? address_of(generator, given) : convert_emitted(generator, given, array->element_type);
				array_arithmetic(generator, op, array, target.address, true, operand, whole, target.address, node);
				continue;
			}
			mlir::Value v;
			mlir::Value current = value_of(generator, target);
			if (is_shift(op)) {
				v = arithmetic(generator, op, current, shift_count(generator, value_of(generator, given), current.getType()),
					target.type, node);
			}
			else {
				mlir::Value operand = convert_emitted(generator, given, target.type);
				v = TokenType::OPERATOR_AND == op ? static_cast<mlir::Value>(LLVM::AndOp::create(generator.builder, generator.loc, current, operand))
					: TokenType::OPERATOR_OR == op ? static_cast<mlir::Value>(LLVM::OrOp::create(generator.builder, generator.loc, current, operand))
					: arithmetic(generator, op, current, operand, target.type, node);
			}
			store(generator, v, target.address);
		}
	}

	// The local a place like x, x.field or x[i] is part of, by its key, or null if it isn't a local's.
	static const void* local_of_place(Generator& generator, const ast::Node* node) {
		while (node != nullptr && !node->children.empty() && ast::NodeType::IDENTIFIER != node->node_type) {
			node = node->children[0];
		}
		if (node == nullptr) {
			return nullptr;
		}
		const CheckedNode* found = head_of(generator, node);
		if (found == nullptr || found->local == nullptr) {
			found = checked(generator, node);
		}
		return found != nullptr ? found->local : nullptr;
	}

	// Every local in node that's assigned to or has its address taken, which needs a slot.
	static void find_locals_in_slots(Generator& generator, const ast::Node* node) {
		if (node == nullptr) {
			return;
		}
		if (is_assignment(node)) {
			const ast::Node* left = node->children[0];
			if (ast::NodeType::LIST == left->node_type) {
				for (const ast::Node* target : left->children) {
					generator.state->in_slot.insert(local_of_place(generator, target));
				}
			}
			else {
				generator.state->in_slot.insert(local_of_place(generator, left));
			}
		}
		if (ast::NodeType::UNARY_OPERATOR == node->node_type && TokenType::SYM_AMPERSAND == node->value.type && !node->children.empty()) {
			generator.state->in_slot.insert(local_of_place(generator, node->children[0]));
		}
		for (const ast::Node* child : node->children) {
			find_locals_in_slots(generator, child);
		}
	}

	/*
	 * Whether a local of type can be kept as a value: a scalar, held in a register, with nothing of it to
	 * take the address of (docs/types.md, Memory Layout), and nothing assigning to it.
	 */
	// ---------------------------------------------------------------------------------------------
	// Debug info for locals (docs/compilation.md, Debug Info): DWARF variables and types, and the debug table

	static LLVM::DIFileAttr debug_file(Generator& generator, const std::string& path);
	static std::string debug_path(Generator& generator);
	static mlir::Location source_location(Generator& generator, const ast::Node* node);
	static LLVM::DITypeAttr debug_type(Generator& generator, TypeInfo const* type);

	static mlir::StringAttr debug_name(Generator& generator, std::string_view name) {
		return name.empty() ? mlir::StringAttr() : mlir::StringAttr::get(generator.context, name);
	}

	static LLVM::DITypeAttr debug_basic(Generator& generator, std::string_view name, size_t size, unsigned encoding) {
		return LLVM::DIBasicTypeAttr::get(generator.context, llvm::dwarf::DW_TAG_base_type, debug_name(generator, name), size * 8,
			encoding);
	}

	// A typedef, tag DW_TAG_typedef, or a pointer, DW_TAG_pointer_type, to a type, which is null for nothing in particular.
	static LLVM::DITypeAttr debug_derived(Generator& generator, unsigned tag, std::string_view name, LLVM::DITypeAttr to,
		size_t size) {
		return LLVM::DIDerivedTypeAttr::get(generator.context, tag, debug_name(generator, name), LLVM::DIFileAttr(), 0,
			LLVM::DIScopeAttr(), to, size * 8, 0, 0, std::nullopt, LLVM::DIFlags::Zero, mlir::Attribute());
	}

	static LLVM::DINodeAttr debug_member(Generator& generator, std::string_view name, LLVM::DITypeAttr type, size_t size,
		size_t offset) {
		return LLVM::DIDerivedTypeAttr::get(generator.context, llvm::dwarf::DW_TAG_member, debug_name(generator, name),
			LLVM::DIFileAttr(), 0, LLVM::DIScopeAttr(), type, size * 8, 0, offset * 8, std::nullopt, LLVM::DIFlags::Zero,
			mlir::Attribute());
	}

	static LLVM::DITypeAttr debug_composite(Generator& generator, unsigned tag, std::string_view name, size_t size, size_t alignment,
		LLVM::DITypeAttr base, LLVM::DIFlags flags, llvm::ArrayRef<LLVM::DINodeAttr> elements) {
		return LLVM::DICompositeTypeAttr::get(generator.context, tag, debug_name(generator, name), LLVM::DIFileAttr(), 0,
			LLVM::DIScopeAttr(), base, flags, size * 8, alignment * 8, LLVM::DIExpressionAttr(), LLVM::DIExpressionAttr(),
			LLVM::DIExpressionAttr(), LLVM::DIExpressionAttr(), mlir::StringAttr(), LLVM::DIDerivedTypeAttr(), elements);
	}

	/*
	 * A pointer to a type, null for rawptr: a struct or union pointed to is its declaration alone, which a debugger finds
	 * by name, so no description refers back to itself, as a list's node would.
	 */
	static LLVM::DITypeAttr debug_pointer(Generator& generator, TypeInfo const* to) {
		TypeInfo const* base = get_base_type(to);
		LLVM::DITypeAttr pointed;
		if (base != nullptr && (TypeInfoVariant::STRUCT == base->variant
			|| (TypeInfoVariant::UNION == base->variant && !static_cast<TypeInfoUnion const*>(base)->null_is_none))) {
			auto iter = generator.debug_declarations.find(base);
			if (iter != generator.debug_declarations.end()) {
				pointed = iter->second;
			}
			else {
				const bool is_union = TypeInfoVariant::STRUCT == base->variant && static_cast<TypeInfoStruct const*>(base)->is_union;
				pointed = debug_composite(generator, is_union ? llvm::dwarf::DW_TAG_union_type : llvm::dwarf::DW_TAG_structure_type,
					to_string(base), 0, 0, LLVM::DITypeAttr(), LLVM::DIFlags::FwdDecl, {});
				generator.debug_declarations.emplace(base, pointed);
			}
		}
		else if (base != nullptr && TypeInfoVariant::VOID != base->variant) {
			pointed = debug_type(generator, to);
		}
		return debug_derived(generator, llvm::dwarf::DW_TAG_pointer_type, "", pointed, POINTER_SIZE);
	}

	// A count and a pointer, as a string or a view is, with the rest of a dynamic array's after them when there are any.
	static LLVM::DITypeAttr debug_counted(Generator& generator, TypeInfo const* type, TypeInfo const* element, bool dynamic) {
		LLVM::DITypeAttr usize = debug_type(generator, BUILTIN_usize);
		LLVM::DITypeAttr raw = debug_derived(generator, llvm::dwarf::DW_TAG_pointer_type, "", LLVM::DITypeAttr(), POINTER_SIZE);
		std::vector<LLVM::DINodeAttr> members{ debug_member(generator, "count", usize, 8, 0),
			debug_member(generator, "data", debug_pointer(generator, element), 8, 8) };
		if (dynamic) {
			members.push_back(debug_member(generator, "capacity", usize, 8, 16));
			members.push_back(debug_member(generator, "allocator_function", raw, 8, 24));
			members.push_back(debug_member(generator, "allocator_data", raw, 8, 32));
		}
		return debug_composite(generator, llvm::dwarf::DW_TAG_structure_type, to_string(type), type->size, 8, LLVM::DITypeAttr(),
			LLVM::DIFlags::Zero, members);
	}

	static LLVM::DITypeAttr debug_array(Generator& generator, std::string_view name, TypeInfo const* type, TypeInfo const* element,
		size_t count) {
		mlir::Attribute counted = mlir::IntegerAttr::get(mlir::IntegerType::get(generator.context, 64), static_cast<int64_t>(count));
		return debug_composite(generator, llvm::dwarf::DW_TAG_array_type, name, type->size, std::max<size_t>(type->alignment, 1),
			debug_type(generator, element), LLVM::DIFlags::Zero,
			{ LLVM::DISubrangeAttr::get(generator.context, counted, mlir::Attribute(), mlir::Attribute(), mlir::Attribute()) });
	}

	static LLVM::DITypeAttr describe_debug_type(Generator& generator, TypeInfo const* type) {
		using namespace llvm::dwarf;
		const std::string name = to_string(type);
		switch (type->variant) {
			case TypeInfoVariant::ALIAS: {
				auto alias = static_cast<TypeInfoAlias const*>(type);
				return debug_derived(generator, DW_TAG_typedef, text_of(alias->name), debug_type(generator, alias->base_type), 0);
			}
			case TypeInfoVariant::INTEGER:
				return debug_basic(generator, name, type->size,
					static_cast<TypeInfoInteger const*>(type)->is_signed ? DW_ATE_signed : DW_ATE_unsigned);
			case TypeInfoVariant::BOOLEAN:
				return debug_basic(generator, name, type->size, DW_ATE_boolean);
			case TypeInfoVariant::CHAR:
				return debug_basic(generator, name, type->size, DW_ATE_UTF);
			case TypeInfoVariant::FLOAT:
				return debug_basic(generator, name, type->size, DW_ATE_float);
			case TypeInfoVariant::COMPLEX:
				return debug_basic(generator, name, type->size, DW_ATE_complex_float);
			case TypeInfoVariant::ENUM: {
				// MLIR has no enumerators, so an enum is its backing integer, by its name
				auto enumeration = static_cast<TypeInfoEnum const*>(type);
				return debug_derived(generator, DW_TAG_typedef, name,
					debug_type(generator, enumeration->backing_type != nullptr ? enumeration->backing_type : BUILTIN_uint), 0);
			}
			case TypeInfoVariant::POINTER: {
				auto pointer = static_cast<TypeInfoPointer const*>(type);
				if (pointer->is_relative) {
					return debug_basic(generator, name, type->size, DW_ATE_signed);
				}
				return debug_pointer(generator, pointer->base_type);
			}
			case TypeInfoVariant::FUNCTION:
			case TypeInfoVariant::TYPE: {
				// Its parameters aren't described, so a struct holding a function that takes the struct isn't circular
				LLVM::DITypeAttr pointed = TypeInfoVariant::FUNCTION == type->variant
					? LLVM::DITypeAttr(LLVM::DISubroutineTypeAttr::get(generator.context, llvm::ArrayRef<LLVM::DITypeAttr>())) : LLVM::DITypeAttr();
				return debug_derived(generator, DW_TAG_typedef, name,
					debug_derived(generator, DW_TAG_pointer_type, "", pointed, POINTER_SIZE), 0);
			}
			case TypeInfoVariant::STRING:
				if (static_cast<TypeInfoString const*>(type)->is_raw) {
					return debug_derived(generator, DW_TAG_typedef, name, debug_pointer(generator, BUILTIN_u8), 0);
				}
				return debug_counted(generator, type, BUILTIN_u8, false);
			case TypeInfoVariant::ANY: {
				LLVM::DITypeAttr raw = debug_derived(generator, DW_TAG_pointer_type, "", LLVM::DITypeAttr(), POINTER_SIZE);
				return debug_composite(generator, DW_TAG_structure_type, name, type->size, 8, LLVM::DITypeAttr(), LLVM::DIFlags::Zero,
					{ debug_member(generator, "data", raw, 8, 0), debug_member(generator, "type", raw, 8, 8) });
			}
			case TypeInfoVariant::ARRAY: {
				auto array = static_cast<TypeInfoArray const*>(type);
				if (ArrayType::STATIC != array->array_type) {
					return debug_counted(generator, type, array->element_type, ArrayType::DYNAMIC == array->array_type);
				}
				return debug_array(generator, "", type, array->element_type, array->count);
			}
			case TypeInfoVariant::VECTOR: {
				auto vector = static_cast<TypeInfoVector const*>(type);
				return debug_array(generator, name, type, vector->element_type, vector->count);
			}
			// Its elements, column by column, as they're stored
			case TypeInfoVariant::MATRIX: {
				auto matrix = static_cast<TypeInfoMatrix const*>(type);
				return debug_array(generator, name, type, matrix->element_type, matrix->rows * matrix->columns);
			}
			case TypeInfoVariant::QUATERNION: {
				auto composite = static_cast<TypeInfoComposite const*>(type);
				return debug_array(generator, name, type, composite->part_type, composite->parts);
			}
			case TypeInfoVariant::STRUCT: {
				auto structure = static_cast<TypeInfoStruct const*>(type);
				std::vector<LLVM::DINodeAttr> members;
				for (const StructMember& member : structure->members) {
					members.push_back(debug_member(generator, text_of(member.name), debug_type(generator, member.member_type),
						member.member_type != nullptr ? member.member_type->size : 0, member.offset));
				}
				return debug_composite(generator, structure->is_union ? DW_TAG_union_type : DW_TAG_structure_type, name, type->size,
					std::max<size_t>(type->alignment, 1), LLVM::DITypeAttr(), LLVM::DIFlags::Zero, members);
			}
			case TypeInfoVariant::UNION: {
				auto union_type = static_cast<TypeInfoUnion const*>(type);
				const size_t some = union_type->value_index();
				if (union_type->null_is_none || union_type->tag_type == nullptr) {
					// Just the pointer, null for None
					TypeInfo const* held = some < union_type->variants.size() && !union_type->variants[some].types.empty()
						? union_type->variants[some].types[0] : nullptr;
					return debug_derived(generator, DW_TAG_typedef, name, held != nullptr ? debug_type(generator, held) : LLVM::DITypeAttr(), 0);
				}
				// The tag, then each variant's values where they are, as a struct's members that overlap
				std::vector<LLVM::DINodeAttr> members{ debug_member(generator, "tag", debug_type(generator, union_type->tag_type),
					union_type->tag_type->size, 0) };
				for (const UnionVariant& variant : union_type->variants) {
					for (size_t i = 0; i < variant.types.size() && i < variant.offsets.size(); ++i) {
						const std::string member = variant.types.size() == 1 ? std::string(text_of(variant.name))
							: std::format("{}.{}", text_of(variant.name), i);
						members.push_back(debug_member(generator, member, debug_type(generator, variant.types[i]), variant.types[i]->size,
							variant.offsets[i]));
					}
				}
				return debug_composite(generator, DW_TAG_structure_type, name, type->size, std::max<size_t>(type->alignment, 1),
					LLVM::DITypeAttr(), LLVM::DIFlags::Zero, members);
			}
			case TypeInfoVariant::ARCHETYPE:
			case TypeInfoVariant::VOID:
				return LLVM::DITypeAttr();
		}
		return LLVM::DITypeAttr();
	}

	/*
	 * A type's DWARF description, made once: base, struct, union, enum, pointer, array and subroutine types, so a
	 * debugger that reads DWARF shows a local's value. Hemera's own debuggers read its schema instead, from the debug
	 * table (debug_table). A plain alias is the type it names, as in a schema; null for void.
	 */
	static LLVM::DITypeAttr debug_type(Generator& generator, TypeInfo const* type) {
		type = get_base_type_or_alias(type);
		if (type == nullptr || TypeInfoVariant::VOID == type->variant || TypeInfoVariant::ARCHETYPE == type->variant) {
			return LLVM::DITypeAttr();
		}
		auto iter = generator.debug_types.find(type);
		if (iter != generator.debug_types.end()) {
			return iter->second;
		}
		LLVM::DITypeAttr made = describe_debug_type(generator, type);
		generator.debug_types.emplace(type, made);
		return made;
	}

	/*
	 * Describe a local to the debugger, with --debug: a DWARF variable at its slot, and a row of the debug table, which
	 * names its type's schema. arg is a parameter's number, from 1, or 0 for any other local.
	 */
	static void describe_local(Generator& generator, const ast::Node* name, TypeInfo const* type, mlir::Value address,
		unsigned arg) {
		FunctionState* state = generator.state;
		if (state == nullptr || !state->debug_info || !state->subprogram || name == nullptr || type == nullptr || !address
			|| ast::NodeType::IDENTIFIER != name->node_type || name->value.value == nullptr) {
			return;
		}
		const std::string text(*name->value.value);
		const unsigned line = name->value.line_number;
		auto variable = LLVM::DILocalVariableAttr::get(generator.context, state->subprogram, debug_name(generator, text),
			debug_file(generator, debug_path(generator)), line, arg, 0, debug_type(generator, type), LLVM::DIFlags::Zero);
		LLVM::DbgDeclareOp::create(generator.builder, source_location(generator, name), address, variable,
			LLVM::DIExpressionAttr::get(generator.context, {}));
		generator.debug_variables.push_back({ state->symbol, text, line, arg, type });
	}

	/*
	 * The debug table (docs/compilation.md, Debug Info), for a program whose debug info goes in a file of its own: each
	 * local's function, name, line, argument number and type, its type as a schema, written by write_schema. "HDBT", the
	 * version (u16), the schemas (u32 count, then each as a u32 size and its bytes), then the functions (u32 count, each
	 * its symbol, its locals' count (u32), and each local: its name, line (u32), argument number (u32, 0 for a local that
	 * isn't a parameter) and schema (u32, its place among the schemas)), then the named types (u32 count, each its name and
	 * its schema's place): the runtime's types a debugger lays memory out by, like the carrier block and fibers. A name is
	 * its length (u32) and its bytes; every number is little-endian.
	 */
	static std::string debug_table(Generator& generator, const std::vector<std::pair<std::string, TypeInfo const*>>& named) {
		std::string out = "HDBT";
		auto number = [&](uint64_t value, size_t count) {
			for (size_t i = 0; i < count; ++i) {
				out.push_back(static_cast<char>((value >> (8 * i)) & 0xff));
			}
		};
		auto name = [&](std::string_view text) {
			number(text.size(), 4);
			out.append(text);
		};
		number(1, 2);
		std::map<TypeInfo const*, size_t> places;
		std::vector<std::vector<uint8_t>> schemas;
		auto place_of = [&](TypeInfo const* type) {
			TypeInfo const* plain = get_base_type_or_alias(type);
			if (!places.contains(plain)) {
				places.emplace(plain, schemas.size());
				schemas.push_back(write_schema(plain));
			}
			return places[plain];
		};
		for (const Generator::DebugVariable& variable : generator.debug_variables) {
			place_of(variable.type);
		}
		for (const auto& [type_name, type] : named) {
			place_of(type);
		}
		number(schemas.size(), 4);
		for (const std::vector<uint8_t>& schema : schemas) {
			number(schema.size(), 4);
			out.append(reinterpret_cast<const char*>(schema.data()), schema.size());
		}
		// Each function's locals together, in the order the functions were generated
		std::vector<std::string> functions;
		std::map<std::string, std::vector<const Generator::DebugVariable*>> locals;
		for (const Generator::DebugVariable& variable : generator.debug_variables) {
			auto [iter, added] = locals.try_emplace(variable.function);
			if (added) {
				functions.push_back(variable.function);
			}
			iter->second.push_back(&variable);
		}
		number(functions.size(), 4);
		for (const std::string& function : functions) {
			name(function);
			const std::vector<const Generator::DebugVariable*>& each = locals[function];
			number(each.size(), 4);
			for (const Generator::DebugVariable* variable : each) {
				name(variable->name);
				number(variable->line, 4);
				number(variable->arg, 4);
				number(places[get_base_type_or_alias(variable->type)], 4);
			}
		}
		number(named.size(), 4);
		for (const auto& [type_name, type] : named) {
			name(type_name);
			number(places[get_base_type_or_alias(type)], 4);
		}
		return out;
	}

	static bool kept_as_value(Generator& generator, const void* key, TypeInfo* type) {
		TypeInfo const* held = base(type);
		// With debug info, every local is in a slot, where its DWARF variable says it is (describe_local)
		if (held == nullptr || key == nullptr || generator.state->in_slot.contains(key) || generator.state->debug_info) {
			return false;
		}
		const TypeInfoVariant variant = held->variant;
		return TypeInfoVariant::INTEGER == variant || TypeInfoVariant::FLOAT == variant || TypeInfoVariant::BOOLEAN == variant
			|| TypeInfoVariant::CHAR == variant || TypeInfoVariant::ENUM == variant || TypeInfoVariant::POINTER == variant
			|| TypeInfoVariant::FUNCTION == variant;
	}

	// x : T = value, x := value, x :: value: a slot for each name, or for a constant, its value's expression.
	static void emit_definition(Generator& generator, ast::Node* definition) {
		std::vector<ast::Node*> names;
		ast::Node* names_node = definition->children[0];
		if (ast::NodeType::LIST == names_node->node_type) {
			names.assign(names_node->children.begin(), names_node->children.end());
		}
		else {
			names.push_back(names_node);
		}
		ast::Node* value_node = nullptr;
		for (size_t i = 1; i < definition->children.size(); ++i) {
			ast::Node* child = definition->children[i];
			if (ast::NodeType::COLON == child->node_type || (ast::NodeType::IDENTIFIER == child->node_type && is_assign(child))) {
				value_node = i + 1 < definition->children.size() ? definition->children[i + 1] : nullptr;
				break;
			}
		}
		// A nested function is generated as its own declaration, wherever it's used (checking.cpp, check_nested_function)
		if (value_node != nullptr && ast::NodeType::FUNCTION == value_node->node_type) {
			return;
		}
		std::vector<TypeInfo*> types;
		bool all_values = true;
		// _ takes a value and drops it
		auto discarded = [](ast::Node* name) { return ast::NodeType::UNDERSCORE == name->node_type; };
		for (size_t i = 0; i < names.size(); ++i) {
			const CheckedNode* found = checked(generator, names[i]);
			const bool is_value = found != nullptr && ValueKind::VALUE == found->kind;
			types.push_back(is_value ? found->type : nullptr);
			all_values = all_values && (is_value || discarded(names[i]));
			// Untyped constants are generated where they're used, as what they're used as
			if (found != nullptr && is_untyped(found->kind) && value_node != nullptr) {
				generator.state->constants[names[i]] = ast::NodeType::LIST == value_node->node_type
					? value_node->children[std::min(i, value_node->children.size() - 1)] : value_node;
			}
		}
		if (!all_values) {
			return;
		}
		std::vector<Emitted> values;
		if (value_node != nullptr && ast::NodeType::UNINITIALIZED != value_node->node_type) {
			values = emit_values(generator, value_node, types);
		}
		for (size_t i = 0; i < names.size(); ++i) {
			if (discarded(names[i])) {
				continue;
			}
			// Never assigned and never pointed at: its value, as it was given
			if (kept_as_value(generator, names[i], types[i])) {
				const Emitted& given = values.empty() ? Emitted{} : values.size() == 1 ? values[0] : values[std::min(i, values.size() - 1)];
				generator.state->values[names[i]] = values.empty() ? zero_of(generator, llvm_type(generator, types[i]))
					: convert_emitted(generator, given, types[i]);
				continue;
			}
			mlir::Value slot = make_slot(generator, types[i]);
			// Declared with ---, it holds whatever was there (docs/types.md, Notes On Types)
			const bool uninitialized = value_node != nullptr && ast::NodeType::UNINITIALIZED == value_node->node_type;
			if (values.empty() && !uninitialized) {
				store_defaults(generator, types[i], slot);
			}
			else if (!values.empty()) {
				const Emitted& given = values.size() == 1 ? values[0] : values[std::min(i, values.size() - 1)];
				store_emitted(generator, given, types[i], slot);
			}
			generator.state->slots[names[i]] = slot;
			describe_local(generator, names[i], types[i], slot);
		}
	}

	// return values: converted to the function's results.
	static void emit_return_statement(Generator& generator, ast::Node* node) {
		TypeInfoFunction const* function = generator.state->type;
		if (node->children.empty() || (node->children.size() == 1 && ast::NodeType::VOID == node->children[0]->node_type)) {
			emit_return(generator, {});
			return;
		}
		std::vector<TypeInfo*> expected;
		for (const FunctionOutput& output : function->output) {
			expected.push_back(output.type);
		}
		std::vector<Emitted> given;
		for (size_t i = 0; i < node->children.size(); ++i) {
			TypeInfo* hint = node->children.size() == expected.size() ? expected[i] : nullptr;
			std::vector<Emitted> each = emit_values(generator, node->children[i], { hint });
			given.insert(given.end(), each.begin(), each.end());
		}
		// Written where the caller said, from where it is if it's in memory, rather than loaded whole
		if (generator.state->result_pointer && given.size() == 1 && expected.size() == 1) {
			store_emitted(generator, given[0], expected[0], generator.state->result_pointer);
			::hmir::HemeraReturnOp::create(generator.builder, generator.loc, mlir::ValueRange{});
			return;
		}
		std::vector<mlir::Value> values;
		// A static array that's somewhere returns as a view of it, not of a copy on this stack
		for (size_t i = 0; i < given.size() && i < expected.size(); ++i) {
			values.push_back(convert_emitted(generator, given[i], expected[i]));
		}
		emit_return(generator, values);
	}

	// A for loop: through a range, or an array's or string's elements, by value or by &.
	static void emit_for(Generator& generator, ast::Node* node) {
		std::vector<ast::Node*> names;
		ast::Node* iterable = nullptr;
		ast::Node* body = nullptr;
		bool after_in = false;
		bool reverse = false;
		for (ast::Node* child : node->children) {
			const ast::NodeType type = child->node_type;
			if (ast::NodeType::IN == type) {
				after_in = true;
			}
			else if (!after_in) {
				names.push_back(child);
			}
			else if (ast::NodeType::BLOCK == type) {
				body = child;
			}
			else if (ast::NodeType::DIRECTIVE == type && is_text(child->value.value, "#reverse")) {
				reverse = true;
			}
			else if (ast::NodeType::DIRECTIVE == type) {
				unsupported(generator, child, std::format("{} on a for loop can't be generated yet", text_of(child->value.value)));
			}
			else if (iterable == nullptr) {
				iterable = child;
			}
		}
		const TokenType op = iterable->value.type;
		const bool is_range = ast::NodeType::BINARY_OPERATOR == iterable->node_type
			&& (TokenType::OPERATOR_RANGE_EXCLUSIVE == op || TokenType::OPERATOR_RANGE_INCLUSIVE == op);
		// A range's bounds, or where the elements are and how many
		TypeInfo* index_type = BUILTIN_usize;
		mlir::Value low;
		mlir::Value high;
		mlir::Value data;
		TypeInfo* element = nullptr;
		if (is_range) {
			index_type = shared_type(generator, iterable->children[0], iterable->children[1], nullptr);
			low = emit_as(generator, iterable->children[0], index_type);
			high = emit_as(generator, iterable->children[1], index_type);
		}
		else {
			Emitted collection = emit_expression(generator, iterable, nullptr);
			TypeInfo const* type = base(collection.type);
			elements_of(generator, collection, type, data, high);
			element = element_of(type);
			low = constant_int(generator, usize_type(generator), 0);
		}
		mlir::Value next = make_slot(generator, index_type);
		const bool inclusive = is_range && TokenType::OPERATOR_RANGE_INCLUSIVE == op;
		/*
		 * #reverse: from the last down to low. Whether there's more decides, so the index never goes
		 * below low, which for an unsigned low of 0 would wrap
		 */
		mlir::Value more;
		if (reverse) {
			more = make_raw_slot(generator, generator.builder.getI1Type(), 1);
			store(generator, compare(generator, inclusive ? TokenType::OPERATOR_LESS_THAN_OR_EQUAL : TokenType::SYM_LT, low, high,
				index_type), more);
			store(generator, inclusive ? high
				: static_cast<mlir::Value>(LLVM::SubOp::create(generator.builder, generator.loc, high, constant_int(generator, high.getType(), 1))),
				next);
		}
		else {
			store(generator, low, next);
		}
		emit_loop(generator, true, [&]() {
			// The index is taken before the body, so continue moves on to the next
			mlir::Value index = load(generator, index_type, next);
			if (reverse) {
				mlir::Value had_more = LLVM::LoadOp::create(generator.builder, generator.loc, generator.builder.getI1Type(), more);
				emit_if(generator, negate(generator, had_more), [&]() {
					emit_break(generator, 1);
					return true;
				}, nullptr);
				store(generator, compare(generator, TokenType::SYM_GT, index, low, index_type), more);
				store(generator, LLVM::SubOp::create(generator.builder, generator.loc, index, constant_int(generator, index.getType(), 1)), next);
			}
			else {
				emit_if(generator, compare(generator, inclusive ? TokenType::SYM_GT : TokenType::OPERATOR_GREATER_THAN_OR_EQUAL,
					index, high, index_type), [&]() {
					emit_break(generator, 1);
					return true;
				}, nullptr);
				store(generator, LLVM::AddOp::create(generator.builder, generator.loc, index, constant_int(generator, index.getType(), 1)), next);
			}
			for (size_t i = 0; i < names.size(); ++i) {
				ast::Node* name = names[i];
				mlir::Value slot;
				if (i == 1) {
					slot = make_slot(generator, BUILTIN_usize);
					store(generator, convert(generator, index, index_type, BUILTIN_usize), slot);
				}
				else if (is_range) {
					slot = make_slot(generator, index_type);
					store(generator, index, slot);
				}
				else if (ast::NodeType::UNARY_OPERATOR == name->node_type && !name->children.empty()) {
					// By reference: a pointer to the element
					slot = make_raw_slot(generator, pointer_type(generator), POINTER_SIZE);
					store(generator, element_address(generator, data, element, index), slot);
					name = name->children[0];
				}
				else {
					slot = make_slot(generator, element);
					store(generator, load(generator, element, element_address(generator, data, element, index)), slot);
				}
				generator.state->slots[name] = slot;
				if (i != 1 && !is_range && ast::NodeType::UNARY_OPERATOR != names[i]->node_type) {
					describe_local(generator, name, element, slot);
				}
				else if (i == 1) {
					describe_local(generator, name, BUILTIN_usize, slot);
				}
				else if (is_range) {
					describe_local(generator, name, index_type, slot);
				}
			}
			emit_scope(generator, [&]() {
				return emit_block(generator, body, mlir::Value(), nullptr);
			});
			return false;
		});
	}

	// loop, with with and while: with wraps the whole loop, and while is checked before each time.
	static void emit_loop_statement(Generator& generator, ast::Node* node) {
		ast::Node* body = nullptr;
		ast::Node* condition = nullptr;
		ast::Node* with = nullptr;
		// #at_least_once: the condition isn't checked the first time around (docs/control_flow.md)
		bool at_least_once = false;
		for (ast::Node* child : node->children) {
			if (ast::NodeType::DIRECTIVE == child->node_type && child->value.value != nullptr
				&& std::string_view(*child->value.value) == "#at_least_once") {
				at_least_once = true;
			}
			else if (ast::NodeType::WITH_CLAUSE == child->node_type) {
				with = child;
			}
			else if (ast::NodeType::BLOCK == child->node_type) {
				body = child;
			}
			else if (ast::NodeType::WHILE_CLAUSE == child->node_type && !child->children.empty()) {
				condition = child->children[0];
			}
		}
		emit_scope(generator, [&]() {
			if (with != nullptr) {
				for (ast::Node* list : with->children) {
					for (ast::Node* statement : list->children) {
						emit_statement(generator, statement);
					}
				}
			}
			// Whether it's the first time around, for #at_least_once
			mlir::Value first;
			if (at_least_once && condition != nullptr) {
				first = make_raw_slot(generator, generator.builder.getI1Type(), 1);
				store(generator, boolean(generator, true), first);
			}
			emit_loop(generator, true, [&]() {
				auto check = [&]() {
					emit_if(generator, negate(generator, emit_condition(generator, condition)), [&]() {
						emit_break(generator, 1);
						return true;
					}, nullptr);
					return false;
				};
				if (condition != nullptr && first) {
					mlir::Value was_first = LLVM::LoadOp::create(generator.builder, generator.loc, generator.builder.getI1Type(), first);
					store(generator, boolean(generator, false), first);
					emit_if(generator, negate(generator, was_first), check, nullptr);
				}
				else if (condition != nullptr) {
					check();
				}
				if (body != nullptr) {
					emit_scope(generator, [&]() {
						return emit_block(generator, body, mlir::Value(), nullptr);
					});
				}
				return false;
			});
			return false;
		});
	}

	// push_context name (field = value...) or from value: a new context for the block.
	static void emit_push_context(Generator& generator, ast::Node* node) {
		Declaration* context_declaration = base_declaration_named(generator, "runtime", "Context");
		TypeInfo* context_type = context_declaration != nullptr ? context_declaration->type_value : nullptr;
		ast::Node* name = node->children.empty() ? nullptr : node->children[0];
		ast::Node* body = node->children.empty() ? nullptr : node->children.back();
		mlir::Value slot = make_slot(generator, context_type);
		bool from = false;
		bool copied = false;
		for (size_t i = 1; i + 1 < node->children.size(); ++i) {
			ast::Node* part = node->children[i];
			if (ast::NodeType::KEYWORD_FROM == part->node_type) {
				// from value: a copy of a whole context, which is the from's child
				from = true;
				if (!part->children.empty()) {
					store(generator, emit_as(generator, part->children[0], context_type), slot);
					copied = true;
				}
				continue;
			}
			if (ast::NodeType::LIST == part->node_type && !from) {
				// The overrides are read before the switch, so they see the old context
				std::vector<std::pair<size_t, mlir::Value>> overrides;
				for (ast::Node* field : part->children) {
					size_t offset = 0;
					TypeInfo* member_type = nullptr;
					std::vector<int64_t> path;
					find_member(generator, static_cast<TypeInfoStruct const*>(base(context_type)), field->children[0]->value.value,
						offset, member_type, path);
					overrides.emplace_back(offset, emit_as(generator, field->children[1], member_type));
				}
				store(generator, load(generator, context_type, generator.state->context), slot);
				for (const auto& [offset, v] : overrides) {
					store(generator, v, offset_address(generator, slot, offset));
				}
				copied = true;
				continue;
			}
			store(generator, emit_as(generator, part, context_type), slot);
			copied = true;
		}
		if (!copied) {
			store(generator, load(generator, context_type, generator.state->context), slot);
		}
		if (name != nullptr && ast::NodeType::IDENTIFIER == name->node_type) {
			generator.state->slots[name] = slot;
		}
		mlir::Value outer = generator.state->context;
		generator.state->context = slot;
		emit_scope(generator, [&]() {
			return body != nullptr && ast::NodeType::BLOCK == body->node_type && emit_block(generator, body, mlir::Value(), nullptr);
		});
		generator.state->context = outer;
	}

	// A statement; returns whether it ended the block (return, break, a call that never returns).
	static bool emit_statement(Generator& generator, ast::Node* statement) {
		if (generator.state != nullptr && generator.state->debug_info) {
			generator.loc = source_location(generator, statement);
		}
		const ast::NodeType type = statement->node_type;
		if (ast::NodeType::DEFINITION == type) {
			emit_definition(generator, statement);
			return false;
		}
		if (is_assignment(statement)) {
			emit_assignment(generator, statement);
			return false;
		}
		if (ast::NodeType::RETURN == type) {
			emit_return_statement(generator, statement);
			return true;
		}
		if (ast::NodeType::GIVE == type) {
			emit_give(generator, statement);
			return true;
		}
		if (ast::NodeType::BREAK == type) {
			uint64_t depth = 1;
			if (!statement->children.empty()) {
				const ast::Node* count = statement->children[0];
				depth = ast::NodeType::KEYWORD_ALL == count->node_type ? loops_and_switches(generator)
					: std::stoull(text_of(count->value.value));
			}
			emit_break(generator, depth);
			return true;
		}
		if (ast::NodeType::CONTINUE == type) {
			emit_continue(generator);
			return true;
		}
		if (ast::NodeType::IF == type) {
			ast::Node* otherwise = else_of(statement);
			// Only the branch that runs, when #is_compile_time decides which
			if (std::optional<bool> known = known_condition(generator, statement->children[0])) {
				if (*known) {
					return emit_block(generator, statement->children[1], mlir::Value(), nullptr);
				}
				if (otherwise == nullptr) {
					return false;
				}
				return ast::NodeType::IF == otherwise->node_type ? emit_statement(generator, otherwise)
					: emit_block(generator, otherwise, mlir::Value(), nullptr);
			}
			emit_if(generator, emit_condition(generator, statement->children[0]), [&]() {
				return emit_block(generator, statement->children[1], mlir::Value(), nullptr);
			}, otherwise == nullptr ? std::function<bool()>() : [&]() {
				return ast::NodeType::IF == otherwise->node_type ? emit_statement(generator, otherwise)
					: emit_block(generator, otherwise, mlir::Value(), nullptr);
			});
			return false;
		}
		if (ast::NodeType::FOR_LOOP == type) {
			emit_for(generator, statement);
			return false;
		}
		if (ast::NodeType::LOOP == type) {
			emit_loop_statement(generator, statement);
			return false;
		}
		if (ast::NodeType::DEFER == type) {
			auto op = ::hmir::HemeraDeferOp::create(generator.builder, generator.loc);
			fill_region(generator, op.getBodyRegion(), [&]() {
				for (ast::Node* deferred : statement->children) {
					emit_statement(generator, deferred);
				}
				return false;
			});
			return false;
		}
		if (ast::NodeType::BLOCK == type) {
			emit_scope(generator, [&]() {
				return emit_block(generator, statement, mlir::Value(), nullptr);
			});
			return false;
		}
		if (ast::NodeType::MATCH == type) {
			emit_match(generator, statement, nullptr, false);
			return false;
		}
		if (ast::NodeType::SWITCH == type) {
			emit_switch(generator, statement);
			return false;
		}
		if (ast::NodeType::PUSH_CONTEXT == type) {
			emit_push_context(generator, statement);
			return false;
		}
		if (ast::NodeType::DIRECTIVE == type) {
			// #run as a statement runs when its function is generated
			if (is_text(statement->value.value, "#run") && !statement->children.empty()) {
				executed_run_statement(generator, statement);
			}
			return false;
		}
		if (emit_expression(generator, statement, nullptr).never_returns) {
			LLVM::UnreachableOp::create(generator.builder, generator.loc);
			return true;
		}
		return false;
	}

	/*
	 * A block's statements, with the branch the checker picked for each #if chain among them; for
	 * a block used as a value, its last statement's value goes in result_slot. Returns whether it
	 * ended itself.
	 */
	static bool emit_block(Generator& generator, ast::Node* block, mlir::Value result_slot, TypeInfo* result_type) {
		for (size_t i = 0; i < block->children.size(); ++i) {
			ast::Node* statement = block->children[i];
			if (ast::NodeType::DIRECTIVE == statement->node_type && is_text(statement->value.value, "#if")) {
				std::vector<ast::Node*> chain{ statement };
				while (i + 1 < block->children.size()
					&& ast::NodeType::DIRECTIVE == block->children[i + 1]->node_type
					&& (is_text(block->children[i + 1]->value.value, "#else_if")
						|| is_text(block->children[i + 1]->value.value, "#else"))) {
					chain.push_back(block->children[++i]);
					if (is_text(chain.back()->value.value, "#else")) {
						break;
					}
				}
				const CheckedNode* chosen = checked(generator, statement);
				if (chosen != nullptr && chosen->variant < chain.size() && !chain[chosen->variant]->children.empty()
					&& emit_block(generator, chain[chosen->variant]->children.back(), mlir::Value(), nullptr)) {
					return true;
				}
				continue;
			}
			const ast::NodeType type = statement->node_type;
			if (i + 1 == block->children.size() && result_slot && ast::NodeType::DEFINITION != type && !is_assignment(statement)
				&& ast::NodeType::RETURN != type && ast::NodeType::GIVE != type && ast::NodeType::BREAK != type && ast::NodeType::CONTINUE != type
				&& ast::NodeType::FOR_LOOP != type && ast::NodeType::LOOP != type && ast::NodeType::BLOCK != type) {
				Emitted result = emit_expression(generator, statement, result_type);
				if (result.never_returns) {
					LLVM::UnreachableOp::create(generator.builder, generator.loc);
					return true;
				}
				store(generator, convert_emitted(generator, result, result_type), result_slot);
				return false;
			}
			if (emit_statement(generator, statement)) {
				return true;
			}
		}
		return false;
	}

	// ---------------------------------------------------------------------------------------------
	// Functions, constants and the entry point

	// A source file's debug info: its name and folder.
	static LLVM::DIFileAttr debug_file(Generator& generator, const std::string& path) {
		auto iter = generator.debug_files.find(path);
		if (iter != generator.debug_files.end()) {
			return iter->second;
		}
		// Named as source_name names it, with no folder, so the program says nothing about where its sources were
		LLVM::DIFileAttr result = LLVM::DIFileAttr::get(generator.context, path, "");
		generator.debug_files.emplace(path, result);
		return result;
	}

	// The file being generated, for debug info, as source_name names it.
	static std::string debug_path(Generator& generator) {
		return source_name(generator, current_file(generator));
	}

	// Where node is, in the file being generated, or the location so far if it has none.
	static mlir::Location source_location(Generator& generator, const ast::Node* node) {
		if (node == nullptr || node->value.line_number == 0) {
			return generator.loc;
		}
		return mlir::FileLineColLoc::get(generator.builder.getStringAttr(debug_path(generator)), node->value.line_number,
			node->value.column_number);
	}

	/*
	 * A function's debug info, with --debug-info: a DISubprogram on the function's location, so the
	 * locations of what's generated in it become line information (DWARF, or CodeView for PE/COFF)
	 * and stack traces and debuggers can name its frames. Compile-time code has none.
	 */
	static LLVM::DISubprogramAttr attach_subprogram(Generator& generator, LLVM::LLVMFuncOp function, Declaration* declaration) {
		if (generator.options == nullptr || !generator.options->debug_info || generator.compile_time || declaration->node == nullptr) {
			return LLVM::DISubprogramAttr();
		}
		mlir::MLIRContext* context = generator.context;
		const std::string path = debug_path(generator);
		LLVM::DIFileAttr file = debug_file(generator, path);
		if (!generator.compile_unit) {
			generator.compile_unit = LLVM::DICompileUnitAttr::get(mlir::DistinctAttr::create(mlir::UnitAttr::get(context)),
				llvm::dwarf::DW_LANG_C99, file, mlir::StringAttr::get(context, "hemera"), true, LLVM::DIEmissionKind::Full);
		}
		const unsigned line = declaration->node->value.line_number;
		auto type = LLVM::DISubroutineTypeAttr::get(context, llvm::dwarf::DW_CC_normal, {});
		std::string name = text_of(declaration->name);
		if (declaration->package_path != nullptr) {
			name = std::format("{}.{}", std::filesystem::path(text_of(declaration->package_path)).filename().string(), name);
		}
		auto subprogram = LLVM::DISubprogramAttr::get(context, mlir::DistinctAttr::create(mlir::UnitAttr::get(context)),
			generator.compile_unit, file, mlir::StringAttr::get(context, name), function.getSymNameAttr(), file, line, line,
			LLVM::DISubprogramFlags::Definition | LLVM::DISubprogramFlags::Optimized, type, {}, {});
		mlir::Location start = mlir::FileLineColLoc::get(generator.builder.getStringAttr(path), line, declaration->node->value.column_number);
		function->setLoc(mlir::FusedLoc::get(context, { start }, subprogram));
		generator.loc = start;
		/*
		 * Named in intrinsics.function_names' table too, but not where the debug info goes in a file of its own (the back
		 * end's splits_debug_info): there the debug file names functions, and a table naming every function keeps each
		 * alive after it's inlined, several times the program's code
		 */
		const bool split = OSType::SlopOS == generator.options->os && generator.options->startup_code
			&& !generator.options->typed_library;
		if (!split) {
			generator.named_functions.emplace_back(function, name);
		}
		return subprogram;
	}

	static void generate_function(Generator& generator, Declaration* declaration) {
		// An entry function's body, not the code around it
		auto body_iter = generator.entry_bodies.find(declaration);
		LLVM::LLVMFuncOp function = body_iter != generator.entry_bodies.end() ? body_iter->second : generator.functions[declaration];
		auto type = static_cast<TypeInfoFunction const*>(declaration->value_type);
		FunctionState state;
		state.declaration = declaration;
		state.checked = declaration->checked.get();
		state.type = type;
		// An instance's own tree, if it has one, or else the generic's (names.cpp, instance_of)
		ast::Node* body = function_body(declaration);
		mlir::OpBuilder::InsertionGuard guard(generator.builder);
		mlir::Block* entry = function.addEntryBlock(generator.builder);
		state.entry = entry;
		generator.builder.setInsertionPointToEnd(entry);
		FunctionState* outer = generator.state;
		generator.state = &state;
		// Each statement's location, under the function's subprogram, with debug info
		const mlir::Location outer_location = generator.loc;
		state.subprogram = attach_subprogram(generator, function, declaration);
		state.debug_info = static_cast<bool>(state.subprogram);
		state.symbol = function.getSymName().str();
		if (generator.collecting && state.checked == nullptr && body != nullptr) {
			// Compile-time code that runs once this is checked
			generator.unchecked.push_back(declaration);
			LLVM::UnreachableOp::create(generator.builder, generator.loc);
			generator.state = outer;
			generator.loc = outer_location;
			return;
		}
		if (state.checked == nullptr || body == nullptr) {
			unsupported(generator, declaration->node, std::format("{} wasn't checked, so it can't be generated",
				text_of(declaration->name)));
			LLVM::UnreachableOp::create(generator.builder, generator.loc);
			generator.state = outer;
			generator.loc = outer_location;
			return;
		}
		const bool with_context = takes_context(generator, type, declaration);
		const bool through_pointer = result_through_pointer(type);
		const unsigned first = (with_context ? 1 : 0) + (through_pointer ? 1 : 0);
		state.result_pointer = through_pointer ? static_cast<mlir::Value>(entry->getArgument(0)) : mlir::Value();
		state.context = with_context ? static_cast<mlir::Value>(entry->getArgument(through_pointer ? 1 : 0)) : mlir::Value();
		find_locals_in_slots(generator, body);
		/*
		 * Parameters and named results in slots, but for a parameter kept as its value; one too large for
		 * registers is the caller's copy already
		 */
		for (size_t i = 0; i < state.checked->parameters.size() && i < type->input.size(); ++i) {
			mlir::Value argument = entry->getArgument(static_cast<unsigned>(i) + first);
			const auto* parameter = static_cast<const ast::Node*>(state.checked->parameters[i]);
			if (parameter_by_pointer(type, type->input[i])) {
				state.slots[state.checked->parameters[i]] = argument;
				describe_local(generator, parameter, type->input[i].type, argument, static_cast<unsigned>(i) + 1);
				continue;
			}
			if (kept_as_value(generator, state.checked->parameters[i], type->input[i].type)) {
				state.values[state.checked->parameters[i]] = argument;
				continue;
			}
			mlir::Value slot = make_raw_slot(generator, argument.getType(), std::max<size_t>(type->input[i].type->alignment, 1));
			store(generator, argument, slot);
			state.slots[state.checked->parameters[i]] = slot;
			describe_local(generator, parameter, type->input[i].type, slot, static_cast<unsigned>(i) + 1);
		}
		for (size_t i = 0; i < state.checked->outputs.size() && i < type->output.size(); ++i) {
			if (state.checked->outputs[i] != nullptr) {
				mlir::Value slot = make_slot(generator, type->output[i].type);
				store_zero(generator, type->output[i].type, slot);
				state.slots[state.checked->outputs[i]] = slot;
			}
		}
		if (!emit_block(generator, body, mlir::Value(), nullptr)) {
			// Falling off the end, which the checker allows only without results
			if (type->output.empty()) {
				::hmir::HemeraReturnOp::create(generator.builder, generator.loc, mlir::ValueRange{});
			}
			else {
				LLVM::UnreachableOp::create(generator.builder, generator.loc);
			}
		}
		generator.state = outer;
		generator.loc = outer_location;
	}

	// A typed constant's global, read-only, made the first time it's used.
	static LLVM::GlobalOp global_for(Generator& generator, Declaration* declaration) {
		auto iter = generator.globals.find(declaration);
		if (iter != generator.globals.end()) {
			return iter->second;
		}
		mlir::Type type = llvm_type(generator, declaration->value_type);
		mlir::OpBuilder::InsertionGuard guard(generator.builder);
		generator.builder.setInsertionPointToEnd(generator.module.getBody());
		// #externally_initialized ones can be replaced in the image, so they aren't constant to LLVM
		LLVM::GlobalOp global = LLVM::GlobalOp::create(generator.builder, generator.loc, type,
			!declaration->externally_initialized, LLVM::Linkage::Internal, symbol_for(generator, declaration),
			mlir::Attribute(), std::max<size_t>(declaration->value_type->alignment, 1));
		if (declaration->section != nullptr) {
			global.setSectionAttr(generator.builder.getStringAttr(text_of(declaration->section)));
		}
		if (declaration->externally_initialized) {
			global.setExternallyInitialized(true);
			generator.used.push_back(global);
		}
		if (has_name_directive(declaration, "#export")) {
			global.setLinkage(LLVM::Linkage::External);
			global.setSymName(export_symbol(declaration));
		}
		generator.globals[declaration] = global;
		generator.builder.setInsertionPointToStart(generator.builder.createBlock(&global.getInitializerRegion()));
		ast::Node* value_node = definition_value(declaration->node);
		FunctionState* outer = generator.state;
		generator.state = nullptr;
		mlir::Value initial = value_node == nullptr || ast::NodeType::UNINITIALIZED == value_node->node_type
			? zero_of(generator, type) : emit_constant_value(generator, declaration, declaration->value_type, value_node);
		generator.state = outer;
		// A union's variant built as its own shape (make_variant): the global has that type, and the same bytes
		if (initial.getType() != type) {
			global.setGlobalType(initial.getType());
		}
		LLVM::ReturnOp::create(generator.builder, generator.loc, initial);
		return global;
	}

	/*
	 * The instructions moving the carrier register (docs/calling_convention.md, Carrier Register) into an
	 * operand, and from one: r14 on x86-64, x28 on AArch64, s11 on RISC-V.
	 */
	static const char* carrier_to_operand(const Generator& generator) {
		const ArchType architecture = generator.options->architecture;
		return ArchType::aarch64 == architecture ? "mov $0, x28" : ArchType::riscv64 == architecture ? "mv $0, s11" : "movq %r14, $0";
	}

	static const char* operand_to_carrier(const Generator& generator) {
		const ArchType architecture = generator.options->architecture;
		return ArchType::aarch64 == architecture ? "mov x28, $0" : ArchType::riscv64 == architecture ? "mv s11, $0" : "movq $0, %r14";
	}

	// Whether the target is Linux on an architecture whose start and system calls the compiler knows.
	static bool hosted_linux(const Generator& generator) {
		const ArchType architecture = generator.options->architecture;
		return OSType::Linux == generator.options->os
			&& (ArchType::x86_64 == architecture || ArchType::aarch64 == architecture || ArchType::riscv64 == architecture);
	}

	// A hosted program for macOS, whose entry dyld calls as C's main, after libSystem has set itself up.
	static bool hosted_mac(const Generator& generator) {
		const ArchType architecture = generator.options->architecture;
		return (OSType::MacOSX == generator.options->os || OSType::Darwin == generator.options->os)
			&& (ArchType::x86_64 == architecture || ArchType::aarch64 == architecture);
	}

	/*
	 * A hosted program's entry: a zeroed context for main, whose result, if it has one, is the
	 * exit code.
	 */
	static void generate_entry(Generator& generator, Declaration* main, bool windows) {
		Declaration* context_declaration = base_declaration_named(generator, "runtime", "Context");
		TypeInfo* context_type = context_declaration != nullptr ? context_declaration->type_value : nullptr;
		auto main_type = static_cast<TypeInfoFunction const*>(main->value_type);
		LLVM::LLVMFuncOp main_function = function_for(generator, main);
		mlir::OpBuilder::InsertionGuard guard(generator.builder);
		generator.builder.setInsertionPointToEnd(generator.module.getBody());
		mlir::Type i32 = integer_type(generator, 4);
		/*
		 * On Linux the entry is called as C's main is, with argc, argv and envp: by libc when the
		 * program links C, and by _start otherwise, which finds them on the stack the kernel set up. On macOS
		 * dyld calls it the same way, as the program's LC_MAIN, and exits with its result
		 */
		const bool linux_x86 = hosted_linux(generator) || hosted_mac(generator);
		/*
		 * On SlopOS the entry is where the process starts, called as a function is with one argument, the
		 * process's startup block, and nothing to return to: it ends the process with main's result
		 */
		const bool slop_os = OSType::SlopOS == generator.options->os;
		/*
		 * On UEFI the entry is the image's, called by the firmware with its handle and the system table, in UEFI's
		 * convention, which is LLVM's C convention for the target; it ends the program with main's result through Exit
		 */
		const bool uefi = OSType::UEFI == generator.options->os;
		std::vector<mlir::Type> entry_parameters;
		if (linux_x86) {
			entry_parameters = { i32, pointer_type(generator), pointer_type(generator) };
		}
		else if (slop_os) {
			entry_parameters = { pointer_type(generator) };
		}
		else if (uefi) {
			entry_parameters = { pointer_type(generator), pointer_type(generator) };
		}
		auto entry_function = LLVM::LLVMFuncOp::create(generator.builder, generator.loc, HOSTED_ENTRY_SYMBOL,
			LLVM::LLVMFunctionType::get(i32, entry_parameters));
		mlir::Block* entry_block = entry_function.addEntryBlock(generator.builder);
		generator.builder.setInsertionPointToEnd(entry_block);
		mlir::Value one = constant_int(generator, usize_type(generator), 1);
		// What the process started with, for runtime.process_arguments and std/os's environment
		LLVM::GlobalOp process = linux_x86 || slop_os || uefi ? process_state_global(generator) : LLVM::GlobalOp();
		size_t uefi_image = 0;
		size_t uefi_system_table = 0;
		if (uefi && process && runtime_offset(generator, "ProcessState", "uefi_image", uefi_image)
			&& runtime_offset(generator, "ProcessState", "uefi_system_table", uefi_system_table)) {
			mlir::Value state = LLVM::AddressOfOp::create(generator.builder, generator.loc, process);
			LLVM::StoreOp::create(generator.builder, generator.loc, entry_block->getArgument(0), offset_address(generator, state, uefi_image));
			LLVM::StoreOp::create(generator.builder, generator.loc, entry_block->getArgument(1), offset_address(generator, state, uefi_system_table));
		}
		size_t startup_block = 0;
		if (slop_os && process && runtime_offset(generator, "ProcessState", "startup_block", startup_block)) {
			mlir::Value state = LLVM::AddressOfOp::create(generator.builder, generator.loc, process);
			LLVM::StoreOp::create(generator.builder, generator.loc, entry_block->getArgument(0), offset_address(generator, state, startup_block));
		}
		size_t argument_count = 0;
		size_t argument_pointers = 0;
		size_t environment_pointers = 0;
		if (linux_x86 && process && runtime_offset(generator, "ProcessState", "argument_count", argument_count)
			&& runtime_offset(generator, "ProcessState", "argument_pointers", argument_pointers)
			&& runtime_offset(generator, "ProcessState", "environment_pointers", environment_pointers)) {
			mlir::Value state = LLVM::AddressOfOp::create(generator.builder, generator.loc, process);
			mlir::Value count = LLVM::SExtOp::create(generator.builder, generator.loc, usize_type(generator), entry_block->getArgument(0));
			LLVM::StoreOp::create(generator.builder, generator.loc, count, offset_address(generator, state, argument_count));
			LLVM::StoreOp::create(generator.builder, generator.loc, entry_block->getArgument(1), offset_address(generator, state, argument_pointers));
			LLVM::StoreOp::create(generator.builder, generator.loc, entry_block->getArgument(2), offset_address(generator, state, environment_pointers));
		}
		mlir::Value context = LLVM::AllocaOp::create(generator.builder, generator.loc, pointer_type(generator),
			llvm_type(generator, context_type), one, static_cast<unsigned>(context_type->alignment));
		store_zero(generator, context_type, context);
		// base/runtime's HOSTED_CONTEXT, like the process heap as the allocator, where it has one
		Declaration* hosted_context = base_declaration_named(generator, "runtime", "HOSTED_CONTEXT");
		if (hosted_context != nullptr) {
			store(generator, emit_constant_value(generator, hosted_context, context_type, nullptr), context);
		}
		/*
		 * A carrier block for the main thread, zeroed: no stack limit to check, no fiber and no
		 * scheduler yet. The carrier register is the caller's to keep, so it's put back if the entry
		 * returns.
		 */
		Declaration* carrier_declaration = base_declaration_named(generator, "runtime", "CarrierBlock");
		mlir::Value callers_carrier;
		if ((ArchType::x86_64 == generator.options->architecture || ArchType::aarch64 == generator.options->architecture
			|| ArchType::riscv64 == generator.options->architecture)
			&& carrier_declaration != nullptr
			&& carrier_declaration->type_value != nullptr) {
			TypeInfo* carrier_type = carrier_declaration->type_value;
			mlir::Value carrier = LLVM::AllocaOp::create(generator.builder, generator.loc, pointer_type(generator),
				llvm_type(generator, carrier_type), one, static_cast<unsigned>(carrier_type->alignment));
			store_zero(generator, carrier_type, carrier);
			// Segments for morestack come from the same allocator as main's context
			size_t segment_allocator = 0;
			size_t allocator = 0;
			if (runtime_offset(generator, "CarrierBlock", "segment_allocator", segment_allocator)
				&& runtime_offset(generator, "Context", "allocator", allocator)) {
				Declaration* allocator_declaration = base_declaration_named(generator, "runtime", "Allocator");
				if (allocator_declaration != nullptr && allocator_declaration->type_value != nullptr) {
					TypeInfo* allocator_type = allocator_declaration->type_value;
					store(generator, load(generator, allocator_type, offset_address(generator, context, allocator)),
						offset_address(generator, carrier, segment_allocator));
				}
			}
			callers_carrier = assembly(generator, integer_type(generator, 8), {}, carrier_to_operand(generator), "=r");
			assembly(generator, mlir::Type(), { carrier }, operand_to_carrier(generator), "r,~{memory}");
			// Where callbacks from foreign code find it, where the runtime has that
			if (Declaration* registers = base_declaration_named(generator, "runtime", "register_carrier")) {
				LLVM::CallOp::create(generator.builder, generator.loc, function_for(generator, registers), mlir::ValueRange{ carrier });
			}
			// Its stack's limit, where the runtime knows it, like SlopOS's from the startup block
			if (Declaration* prepares = base_declaration_named(generator, "runtime", "os_prepare_carrier")) {
				LLVM::CallOp::create(generator.builder, generator.loc, function_for(generator, prepares), mlir::ValueRange{ carrier });
			}
		}
		// Every typed library the program calls loaded and checked, and its imports bound, before main
		if (!generator.options->libraries.empty()) {
			if (Declaration* binds = base_declaration_named(generator, "runtime", "bind_libraries")) {
				LLVM::LLVMFuncOp bind = function_for(generator, binds);
				auto call = LLVM::CallOp::create(generator.builder, generator.loc, bind, mlir::ValueRange{ context });
				call.setCConv(bind.getCConv());
			}
			else {
				unsupported(generator, main->node, "a program calling a typed library needs base's runtime.bind_libraries");
			}
		}
		std::vector<mlir::Value> main_arguments{ context };
		if (slop_os) {
			/*
			* Each handle parameter from the startup grant of its name, and each other one from the value of its name in
			* the grant "arguments" (docs/compilation.md, Entry Parameters)
			*/
			Declaration* finds = base_declaration_named(generator, "runtime", "os_entry_grant");
			Declaration* values = base_declaration_named(generator, "runtime", "os_entry_value");
			for (const FunctionInput& input : main_type->input) {
				const EntryGrant grant = entry_grant_of(input.type);
				if (grant.kind.empty()) {
					if (values == nullptr) {
						unsupported(generator, main->node, "a SlopOS entry's value parameters need base's runtime.os_entry_value");
						break;
					}
					mlir::Value slot = LLVM::AllocaOp::create(generator.builder, generator.loc, pointer_type(generator),
						llvm_type(generator, input.type), one, static_cast<unsigned>(input.type->alignment));
					store_zero(generator, input.type, slot);
					LLVM::LLVMFuncOp decode = function_for(generator, values);
					auto call = LLVM::CallOp::create(generator.builder, generator.loc, decode, mlir::ValueRange{ context,
						string_value(generator, text_of(input.name), BUILTIN_string), type_descriptor(generator, input.type), slot });
					call.setCConv(decode.getCConv());
					main_arguments.push_back(parameter_by_pointer(main_type, input) ? slot : load(generator, input.type, slot));
					continue;
				}
				if (finds == nullptr) {
					unsupported(generator, main->node, "a SlopOS entry's parameters need base's runtime.os_entry_grant");
					break;
				}
				mlir::Value handle = LLVM::CallOp::create(generator.builder, generator.loc, function_for(generator, finds), mlir::ValueRange{
					string_value(generator, text_of(input.name), BUILTIN_string), string_value(generator, grant.kind, BUILTIN_string),
					string_value(generator, grant.protocol, BUILTIN_string),
					constant_int(generator, llvm_type(generator, BUILTIN_bool), grant.optional ? 0 : 1) }).getResult();
				mlir::Value slot = LLVM::AllocaOp::create(generator.builder, generator.loc, pointer_type(generator),
					llvm_type(generator, input.type), one, static_cast<unsigned>(input.type->alignment));
				store_zero(generator, input.type, slot);
				if (grant.optional) {
					// Some (0) with the handle, or None (1) without one
					auto optional = static_cast<TypeInfoUnion const*>(base(input.type));
					mlir::Type tag_type = llvm_type(generator, optional->tag_type);
					// Some's tag for a handle, None's for none, whichever of 0 and 1 each is
					const size_t some = optional->value_index();
					mlir::Value tagged = LLVM::ICmpOp::create(generator.builder, generator.loc,
						some == 1 ? LLVM::ICmpPredicate::ne : LLVM::ICmpPredicate::eq, handle, constant_int(generator, handle.getType(), 0));
					LLVM::StoreOp::create(generator.builder, generator.loc, LLVM::ZExtOp::create(generator.builder, generator.loc, tag_type, tagged),
						slot);
					LLVM::StoreOp::create(generator.builder, generator.loc, handle,
						offset_address(generator, slot, optional->variants[some].offsets[0]));
				}
				else {
					LLVM::StoreOp::create(generator.builder, generator.loc, handle, slot);
				}
				main_arguments.push_back(parameter_by_pointer(main_type, input) ? slot : load(generator, input.type, slot));
			}
		}
		/*
		 * On SlopOS a main that gives back anything but an integer gives a value for its launcher: where results too
		 * large for registers go, or stored after the call, then handed to base's runtime.os_entry_result, which writes
		 * it in the grant "result" and gives the exit code (docs/compilation.md, Entry Results)
		 */
		const bool gives_value = slop_os && main_type->output.size() == 1 && main_type->output[0].type != nullptr
			&& !is_variant(main_type->output[0].type, TypeInfoVariant::INTEGER);
		Declaration* results_writer = gives_value ? base_declaration_named(generator, "runtime", "os_entry_result") : nullptr;
		if (gives_value && results_writer == nullptr) {
			unsupported(generator, main->node, "a SlopOS entry that gives back a value needs base's runtime.os_entry_result");
		}
		mlir::Value given_slot;
		if (result_through_pointer(main_type)) {
			// The wrapper has no function state of its own for results_slot, so its slot's made here
			given_slot = LLVM::AllocaOp::create(generator.builder, generator.loc, pointer_type(generator),
				results_type(generator, main_type), one, static_cast<unsigned>(std::max<size_t>(main_type->output[0].type->alignment, 1)));
			main_arguments.insert(main_arguments.begin(), given_slot);
		}
		auto call = LLVM::CallOp::create(generator.builder, generator.loc, main_function, main_arguments);
		// A real call, so main has a frame of its own: stack traces end at the entry's, which isn't recorded
		call.setNoInlineAttr(generator.builder.getUnitAttr());
		mlir::Value code = constant_int(generator, i32, 0);
		if (gives_value && results_writer != nullptr) {
			TypeInfo const* given_type = main_type->output[0].type;
			if (!given_slot) {
				given_slot = LLVM::AllocaOp::create(generator.builder, generator.loc, pointer_type(generator), llvm_type(generator, given_type), one,
					static_cast<unsigned>(given_type->alignment));
				LLVM::StoreOp::create(generator.builder, generator.loc, call.getResult(), given_slot);
			}
			LLVM::LLVMFuncOp writes = function_for(generator, results_writer);
			auto written = LLVM::CallOp::create(generator.builder, generator.loc, writes, mlir::ValueRange{ context,
				type_descriptor(generator, given_type), given_slot });
			written.setCConv(writes.getCConv());
			code = written.getResult();
		}
		else if (main_type->output.size() == 1 && is_variant(main_type->output[0].type, TypeInfoVariant::INTEGER)) {
			code = call.getResult();
			const unsigned width = code.getType().getIntOrFloatBitWidth();
			if (width > 32) {
				code = LLVM::TruncOp::create(generator.builder, generator.loc, i32, code);
			}
			else if (width < 32) {
				code = LLVM::SExtOp::create(generator.builder, generator.loc, i32, code);
			}
		}
		// The process ends with main's result, through base/runtime, which knows the call
		if (slop_os || uefi) {
			if (Declaration* exits = base_declaration_named(generator, "runtime", "os_exit_process")) {
				LLVM::CallOp::create(generator.builder, generator.loc, function_for(generator, exits), mlir::ValueRange{ code });
			}
			LLVM::UnreachableOp::create(generator.builder, generator.loc);
			return;
		}
		if (!windows) {
			if (callers_carrier) {
				assembly(generator, mlir::Type(), { callers_carrier }, operand_to_carrier(generator), "r,~{memory}");
			}
			LLVM::ReturnOp::create(generator.builder, generator.loc, code);
			const bool aarch64 = ArchType::aarch64 == generator.options->architecture;
			if (OSType::Linux == generator.options->os && aarch64 && generator.c_library) {
				/*
				 * As crt1.o's _start on AArch64: rtld_fini from x0, argc and argv from the stack, the stack
				 * itself as stack_end, no init or fini of its own, and the entry as main
				 */
				generator.module_assembly.push_back(std::format(
					"\t.text\n\t.globl {0}\n\t.p2align 4\n{0}:\n\tmov x29, xzr\n\tmov x30, xzr\n\tmov x5, x0\n"
					"\tldr x1, [sp]\n\tadd x2, sp, #8\n\tmov x6, sp\n\tadrp x0, {1}\n\tadd x0, x0, :lo12:{1}\n"
					"\tmov x3, xzr\n\tmov x4, xzr\n\tbl __libc_start_main\n\tbrk #1\n",
					LINUX_START_SYMBOL, HOSTED_ENTRY_SYMBOL));
			}
			else if (OSType::Linux == generator.options->os && aarch64) {
				/*
				 * As on x86-64, with no C library: argc, argv and envp from the stack, which Linux leaves
				 * 16-byte aligned, the entry called, then exit_group (94) with its result
				 */
				generator.module_assembly.push_back(std::format(
					"\t.text\n\t.globl {0}\n\t.p2align 4\n{0}:\n\tmov x29, xzr\n\tmov x30, xzr\n"
					"\tldr x0, [sp]\n\tadd x1, sp, #8\n\tadd x2, x1, x0, lsl #3\n\tadd x2, x2, #8\n"
					"\tbl {1}\n\tmov x8, #94\n\tsvc #0\n\tbrk #1\n",
					LINUX_START_SYMBOL, HOSTED_ENTRY_SYMBOL));
			}
			const bool riscv64 = ArchType::riscv64 == generator.options->architecture;
			if (OSType::Linux == generator.options->os && riscv64 && generator.c_library) {
				/*
				 * As glibc's _start on RISC-V: rtld_fini from a0, argc and argv from the stack, the stack aligned as
				 * stack_end, no init or fini of its own, and the entry as main
				 */
				generator.module_assembly.push_back(std::format(
					"\t.text\n\t.globl {0}\n\t.p2align 2\n{0}:\n\tli s0, 0\n\tli ra, 0\n\tmv a5, a0\n"
					"\tld a1, 0(sp)\n\taddi a2, sp, 8\n\tandi sp, sp, -16\n\tmv a6, sp\n\tlla a0, {1}\n"
					"\tli a3, 0\n\tli a4, 0\n\tcall __libc_start_main\n\tebreak\n",
					LINUX_START_SYMBOL, HOSTED_ENTRY_SYMBOL));
			}
			else if (OSType::Linux == generator.options->os && riscv64) {
				/*
				 * As on AArch64, with no C library: argc, argv and envp from the stack, which Linux leaves 16-byte
				 * aligned, the entry called, then exit_group (94) with its result
				 */
				generator.module_assembly.push_back(std::format(
					"\t.text\n\t.globl {0}\n\t.p2align 2\n{0}:\n\tli s0, 0\n\tli ra, 0\n"
					"\tld a0, 0(sp)\n\taddi a1, sp, 8\n\tslli a2, a0, 3\n\tadd a2, a2, a1\n\taddi a2, a2, 8\n"
					"\tcall {1}\n\tli a7, 94\n\tecall\n\tebreak\n",
					LINUX_START_SYMBOL, HOSTED_ENTRY_SYMBOL));
			}
			if (OSType::Linux == generator.options->os && ArchType::x86_64 == generator.options->architecture && generator.c_library) {
				/*
				 * Linking C, the program starts through libc, which sets itself up first and calls the
				 * entry as main, then exits with its result through exit, which flushes C's streams. The
				 * same as crt1.o's _start: argc and argv from the stack, rtld_fini from rdx, the stack
				 * aligned, and no init or fini of its own.
				 */
				generator.module_assembly.push_back(std::format(
					"\t.text\n\t.globl {0}\n\t.p2align 4\n{0}:\n\txorl %ebp, %ebp\n\tmovq %rdx, %r9\n\tpopq %rsi\n"
					"\tmovq %rsp, %rdx\n\tandq $-16, %rsp\n\tpushq %rax\n\tpushq %rsp\n\txorl %r8d, %r8d\n\txorl %ecx, %ecx\n"
					"\tleaq {1}(%rip), %rdi\n\tcallq __libc_start_main\n\thlt\n",
					LINUX_START_SYMBOL, HOSTED_ENTRY_SYMBOL));
			}
			else if (OSType::Linux == generator.options->os && ArchType::x86_64 == generator.options->architecture) {
				/*
				 * Linux starts a static program at _start, with the stack pointer 16-byte aligned rather
				 * than as a call leaves it, and nothing to return to: it calls the entry with argc, argv
				 * and envp from the stack (argc, then argv's pointers and a null, then envp's), then ends
				 * the process with exit_group and the entry's result. No C library, so nothing else runs
				 * first.
				 */
				generator.module_assembly.push_back(std::format(
					"\t.text\n\t.globl {0}\n\t.p2align 4\n{0}:\n\txorl %ebp, %ebp\n\tmovq (%rsp), %rdi\n"
					"\tleaq 8(%rsp), %rsi\n\tleaq 16(%rsp,%rdi,8), %rdx\n\tandq $-16, %rsp\n"
					"\tcallq {1}\n\tmovl %eax, %edi\n\tmovl $231, %eax\n\tsyscall\n\tud2\n",
					LINUX_START_SYMBOL, HOSTED_ENTRY_SYMBOL));
			}
			return;
		}
		/*
		 * On Windows, returning from the entry only ends its thread, and the process ends with the
		 * last thread's exit code, which may be a loader worker's. ExitProcess ends it with ours.
		 */
		LLVM::LLVMFuncOp exit_process;
		{
			mlir::OpBuilder::InsertionGuard declaration_guard(generator.builder);
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			exit_process = LLVM::LLVMFuncOp::create(generator.builder, generator.loc, "ExitProcess",
				LLVM::LLVMFunctionType::get(LLVM::LLVMVoidType::get(generator.context), { i32 }));
			// LLVM refers to _fltused from code using floating point on Windows; the C runtime would define it
			LLVM::GlobalOp::create(generator.builder, generator.loc, i32, false, LLVM::Linkage::External, "_fltused",
				generator.builder.getI32IntegerAttr(0));
		}
		LLVM::CallOp::create(generator.builder, generator.loc, exit_process, mlir::ValueRange{ code });
		LLVM::UnreachableOp::create(generator.builder, generator.loc);
	}

	// Declarations by package path, then name, so what's generated from them comes out in the same order every time.
	static void sort_by_name(std::vector<Declaration*>& declarations) {
		const auto text = [](InternedString name) { return name != nullptr ? std::string_view(*name) : std::string_view(); };
		std::sort(declarations.begin(), declarations.end(), [&](const Declaration* a, const Declaration* b) {
			return std::make_pair(text(a->package_path), text(a->name)) < std::make_pair(text(b->package_path), text(b->name));
		});
	}

	/*
	 * What's kept though nothing in the program uses it: #externally_initialized constants, which
	 * something outside fills in, like Limine's requests, and #export functions and constants.
	 */
	static void generate_kept(Generator& generator) {
		std::vector<Declaration*> declarations;
		{
			std::scoped_lock<std::mutex> lock(generator.names.mutex);
			for (const auto& [key, declaration] : generator.names.declarations) {
				declarations.push_back(declaration);
			}
		}
		// The map is ordered by the names' addresses, which change from run to run; the output shouldn't
		sort_by_name(declarations);
		// Code only exists at compile time: a macro, or a function taking or giving it, can't be in the program
		auto only_compile_time = [&](Declaration* declaration) {
			auto is_code = [&](TypeInfo const* type) {
				TypeInfo const* base_type = type != nullptr ? get_base_type(type) : nullptr;
				return base_type != nullptr && TypeInfoVariant::STRUCT == base_type->variant
					&& is_code_struct(generator, static_cast<TypeInfoStruct const*>(base_type));
			};
			TypeInfo const* type = get_base_type(declaration->value_type);
			if (is_macro_function(declaration) || type == nullptr || TypeInfoVariant::FUNCTION != type->variant) {
				return is_macro_function(declaration);
			}
			auto function = static_cast<TypeInfoFunction const*>(type);
			return std::any_of(function->input.begin(), function->input.end(), [&](const FunctionInput& input) { return is_code(input.type); })
				|| std::any_of(function->output.begin(), function->output.end(), [&](const FunctionOutput& output) { return is_code(output.type); });
		};
		for (Declaration* declaration : declarations) {
			if (declaration->generic != nullptr || declaration->value_type == nullptr || declaration->failed) {
				continue;
			}
			const bool exported = has_name_directive(declaration, "#export");
			if (DeclarationKind::VALUE == declaration->kind && (declaration->externally_initialized || exported)) {
				global_for(generator, declaration);
			}
			else if (DeclarationKind::FUNCTION == declaration->kind && exported && !is_intrinsic(declaration)) {
				function_for(generator, declaration);
			}
			// --generate-all: every function, used or not, but those that only run at compile time
			else if (DeclarationKind::FUNCTION == declaration->kind && generator.options->generate_all && !is_intrinsic(declaration)
				&& declaration->node != nullptr && !is_constraint_function(declaration) && !only_compile_time(declaration)) {
				function_for(generator, declaration);
			}
		}
	}

	/*
	 * intrinsics.function_names' table, if the program asks for it, as runtime.FunctionName: each
	 * function with debug info's start and name, and every other function the module defines, with
	 * no name, since where one starts is where the one before it ends.
	 */
	static void generate_function_names(Generator& generator) {
		if (!generator.function_names) {
			return;
		}
		if (!generator.named_functions.empty()) {
			std::set<mlir::Operation*> named;
			for (auto& [function, name] : generator.named_functions) {
				named.insert(function.getOperation());
			}
			for (LLVM::LLVMFuncOp function : generator.module.getOps<LLVM::LLVMFuncOp>()) {
				if (!function.isExternal() && !named.contains(function.getOperation())) {
					generator.named_functions.emplace_back(function, "");
				}
			}
		}
		mlir::OpBuilder::InsertionGuard guard(generator.builder);
		mlir::Type view_type = generator.function_names.getGlobalType();
		auto view_struct = llvm::cast<LLVM::LLVMStructType>(view_type);
		TypeInfo* entry_info = static_cast<TypeInfoArray const*>(base(generator.function_names_type))->element_type;
		mlir::Type entry_type = llvm_type(generator, entry_info);
		const size_t count = generator.named_functions.size();
		LLVM::GlobalOp table;
		if (count > 0) {
			generator.builder.setInsertionPointToEnd(generator.module.getBody());
			mlir::Type table_type = LLVM::LLVMArrayType::get(entry_type, count);
			table = LLVM::GlobalOp::create(generator.builder, generator.loc, table_type, true, LLVM::Linkage::Internal,
				"hemera.function_table", mlir::Attribute(), 8);
			generator.builder.setInsertionPointToStart(generator.builder.createBlock(&table.getInitializerRegion()));
			mlir::Value entries = LLVM::UndefOp::create(generator.builder, generator.loc, table_type);
			mlir::Type usize = usize_type(generator);
			for (size_t i = 0; i < count; ++i) {
				const auto& [function, name] = generator.named_functions[i];
				const int64_t index = static_cast<int64_t>(i);
				entries = insert(generator, entries, LLVM::AddressOfOp::create(generator.builder, generator.loc, function), { index, 0 });
				entries = insert(generator, entries, constant_int(generator, usize, static_cast<int64_t>(name.size())), { index, 1, 0 });
				entries = insert(generator, entries, string_bytes(generator, name), { index, 1, 1 });
			}
			LLVM::ReturnOp::create(generator.builder, generator.loc, entries);
		}
		generator.builder.setInsertionPointToStart(generator.builder.createBlock(&generator.function_names.getInitializerRegion()));
		mlir::Value view = LLVM::UndefOp::create(generator.builder, generator.loc, view_struct);
		view = insert(generator, view, constant_int(generator, view_struct.getBody()[0], static_cast<int64_t>(count)), { 0 });
		view = insert(generator, view, table ? static_cast<mlir::Value>(LLVM::AddressOfOp::create(generator.builder, generator.loc, table))
			: zero_of(generator, pointer_type(generator)), { 1 });
		LLVM::ReturnOp::create(generator.builder, generator.loc, view);
	}

	// A declaration in one of std's packages, like schema's hash, if the program has that package.
	static Declaration* std_declaration_named(Generator& generator, std::string_view folder, std::string_view name) {
		auto std_folder = generator.options->builtin_paths.find(BuiltinPackage::STD);
		if (std_folder == generator.options->builtin_paths.end()) {
			return nullptr;
		}
		std::error_code error;
		const std::filesystem::path package = std::filesystem::canonical(std_folder->second / folder, error);
		if (error) {
			return nullptr;
		}
		std::scoped_lock<std::mutex> lock(generator.names.mutex);
		auto iter = generator.names.declarations.find(std::make_pair(intern(package.string()), intern(std::string(name))));
		return iter != generator.names.declarations.end() ? iter->second : nullptr;
	}

	/*
	 * Each type's schema hash (docs/types.md, Schemas), from std's schema.hash, run while compiling as #run code is, so
	 * the compiler and the program can't disagree on it. Empty, reported, if it can't be run.
	 */
	static std::vector<std::array<uint8_t, 32>> schema_hashes(Generator& generator, const std::vector<TypeInfo const*>& types) {
		Declaration* hash = std_declaration_named(generator, "schema", "hash");
		auto signature = hash != nullptr ? static_cast<TypeInfoFunction const*>(hash->value_type) : nullptr;
		if (signature == nullptr || TypeInfoVariant::FUNCTION != signature->variant || signature->output.size() != 1
			|| signature->output[0].type == nullptr || signature->output[0].type->size != 32) {
			unsupported(generator, nullptr, "typed libraries need std's schema.hash, for their types' hashes");
			return {};
		}
		std::vector<CompileTimeValue> values(types.size());
		std::vector<CompileTimeItem> items;
		for (size_t i = 0; i < types.size(); ++i) {
			CompileTimeItem item{ nullptr, signature->output[0].type, nullptr, hash, &values[i] };
			TypeInfo const* type = types[i];
			item.emit = [hash, signature, type, i](Generator& compiled) {
				mlir::Value destination = LLVM::LoadOp::create(compiled.builder, compiled.loc, pointer_type(compiled),
					offset_address(compiled, compiled.state->entry->getArgument(0), i * 8));
				std::vector<mlir::Value> arguments{ destination };
				if (takes_context(compiled, signature, hash)) {
					arguments.push_back(compiled.state->context);
				}
				arguments.push_back(type_descriptor(compiled, type));
				LLVM::LLVMFuncOp function = function_for(compiled, hash);
				auto call = LLVM::CallOp::create(compiled.builder, compiled.loc, function, arguments);
				call.setCConv(function.getCConv());
			};
			items.push_back(std::move(item));
		}
		std::vector<Declaration*> unchecked;
		if (items.empty()) {
			return {};
		}
		if (!run_items(generator, items, &unchecked, false, nullptr) || !unchecked.empty()) {
			unsupported(generator, nullptr, "std's schema.hash couldn't be run for a typed library's types");
			return {};
		}
		std::vector<std::array<uint8_t, 32>> result(types.size());
		for (size_t i = 0; i < types.size(); ++i) {
			for (size_t j = 0; j < 32 && j < values[i].bytes.size(); ++j) {
				result[i][j] = values[i].bytes[j];
			}
		}
		return result;
	}

	// 32 bytes as a constant u8[32].
	static mlir::Value hash_value(Generator& generator, const std::array<uint8_t, 32>& hash) {
		mlir::Type type = LLVM::LLVMArrayType::get(integer_type(generator, 1), 32);
		return LLVM::ConstantOp::create(generator.builder, generator.loc, type,
			generator.builder.getStringAttr(llvm::StringRef(reinterpret_cast<const char*>(hash.data()), hash.size())));
	}

	// A view's value: count, then a pointer to its elements, or null.
	static mlir::Value view_value(Generator& generator, mlir::Type type, size_t count, mlir::Value elements) {
		mlir::Value view = LLVM::UndefOp::create(generator.builder, generator.loc, type);
		view = insert(generator, view, constant_int(generator, usize_type(generator), static_cast<int64_t>(count)), { 0 });
		return insert(generator, view, elements ? elements : zero_of(generator, pointer_type(generator)), { 1 });
	}

	// A base/runtime struct's type, or null, reported, if base doesn't have it.
	static TypeInfo* runtime_struct(Generator& generator, std::string_view name) {
		Declaration* declaration = base_declaration_named(generator, "runtime", name);
		TypeInfo* type = declaration != nullptr ? declaration->type_value : nullptr;
		if (type == nullptr || TypeInfoVariant::STRUCT != type->variant) {
			unsupported(generator, nullptr, std::format("typed libraries need base's runtime.{}", name));
			return nullptr;
		}
		return type;
	}

	/*
	 * A typed library's interface record (docs/compilation.md, Typed Libraries), the global hemera_interface: each
	 * #export function of its package, by name, with its type's schema hash and its address, and the calling
	 * convention and Context's schema hash it's built for.
	 */
	static void generate_interface(Generator& generator) {
		std::vector<Declaration*> exports;
		{
			std::scoped_lock<std::mutex> lock(generator.names.mutex);
			for (const auto& [key, declaration] : generator.names.declarations) {
				if (declaration != nullptr && declaration->package_path == generator.input_package && DeclarationKind::FUNCTION == declaration->kind
					&& declaration->generic == nullptr && declaration->node != nullptr && declaration->value_type != nullptr
					&& TypeInfoVariant::FUNCTION == declaration->value_type->variant && has_name_directive(declaration, "#export")) {
					exports.push_back(declaration);
				}
			}
		}
		std::sort(exports.begin(), exports.end(), [](Declaration* a, Declaration* b) { return text_of(a->name) < text_of(b->name); });
		TypeInfo* interface_type = runtime_struct(generator, "LibraryInterface");
		TypeInfo* export_type = runtime_struct(generator, "LibraryExport");
		TypeInfo* context_type = runtime_struct(generator, "Context");
		if (interface_type == nullptr || export_type == nullptr || context_type == nullptr) {
			return;
		}
		std::vector<TypeInfo const*> types{ context_type };
		for (Declaration* each : exports) {
			types.push_back(each->value_type);
		}
		const std::vector<std::array<uint8_t, 32>> hashes = schema_hashes(generator, types);
		if (hashes.size() != types.size()) {
			return;
		}
		mlir::OpBuilder& b = generator.builder;
		mlir::OpBuilder::InsertionGuard guard(b);
		b.setInsertionPointToEnd(generator.module.getBody());
		LLVM::GlobalOp table;
		if (!exports.empty()) {
			mlir::Type table_type = LLVM::LLVMArrayType::get(llvm_type(generator, export_type), exports.size());
			table = LLVM::GlobalOp::create(b, generator.loc, table_type, true, LLVM::Linkage::Internal, "hemera.interface_exports",
				mlir::Attribute(), 8);
			mlir::OpBuilder::InsertionGuard initializing(b);
			b.setInsertionPointToStart(b.createBlock(&table.getInitializerRegion()));
			mlir::Value entries = LLVM::UndefOp::create(b, generator.loc, table_type);
			for (size_t i = 0; i < exports.size(); ++i) {
				ConstantStruct entry(generator, export_type);
				entry.text("name", text_of(exports[i]->name));
				entry.set("type_hash", [&](TypeInfo*) { return hash_value(generator, hashes[i + 1]); });
				entry.set("function", [&](TypeInfo*) {
					return LLVM::AddressOfOp::create(b, generator.loc, function_for(generator, exports[i])).getResult();
				});
				entries = insert(generator, entries, entry.whole, { static_cast<int64_t>(i) });
			}
			LLVM::ReturnOp::create(b, generator.loc, entries);
		}
		b.setInsertionPointToEnd(generator.module.getBody());
		auto record = LLVM::GlobalOp::create(b, generator.loc, llvm_type(generator, interface_type), true, LLVM::Linkage::External,
			"hemera_interface", mlir::Attribute(), 8);
		b.setInsertionPointToStart(b.createBlock(&record.getInitializerRegion()));
		ConstantStruct interface(generator, interface_type);
		interface.number("magic", LIBRARY_MAGIC);
		interface.number("convention", LIBRARY_CONVENTION);
		interface.set("context_hash", [&](TypeInfo*) { return hash_value(generator, hashes[0]); });
		interface.set("exports", [&](TypeInfo* field) {
			return view_value(generator, llvm_type(generator, field), exports.size(),
				table ? static_cast<mlir::Value>(LLVM::AddressOfOp::create(b, generator.loc, table)) : mlir::Value());
		});
		LLVM::GlobalOp state = process_state_global(generator);
		if (state) {
			LLVM::GlobalOp shared = process_state_pointer_global(generator, state);
			interface.set("process_state", [&](TypeInfo*) { return LLVM::AddressOfOp::create(b, generator.loc, shared).getResult(); });
		}
		LLVM::ReturnOp::create(b, generator.loc, interface.whole);
		generator.used.push_back(record);
	}

	/*
	 * The program's import table (intrinsics.library_imports), once every function is generated: each export of a
	 * library it calls, with its library's file, its name, its type's schema hash and its slot, and the calling
	 * convention and Context's schema hash it was built for.
	 */
	static void generate_library_imports(Generator& generator) {
		if (!generator.library_imports) {
			return;
		}
		mlir::OpBuilder& b = generator.builder;
		mlir::OpBuilder::InsertionGuard guard(b);
		TypeInfo* imports_type = generator.library_imports_type;
		TypeInfo* import_type = runtime_struct(generator, "LibraryImport");
		TypeInfo* context_type = runtime_struct(generator, "Context");
		if (import_type == nullptr || context_type == nullptr) {
			return;
		}
		std::vector<TypeInfo const*> types{ context_type };
		for (const Generator::LinkedImport& each : generator.linked_imports) {
			types.push_back(each.declaration->value_type);
		}
		std::vector<std::array<uint8_t, 32>> hashes;
		if (!generator.linked_imports.empty()) {
			hashes = schema_hashes(generator, types);
			if (hashes.size() != types.size()) {
				return;
			}
		}
		const size_t count = generator.linked_imports.size();
		LLVM::GlobalOp table;
		if (count > 0) {
			b.setInsertionPointToEnd(generator.module.getBody());
			mlir::Type table_type = LLVM::LLVMArrayType::get(llvm_type(generator, import_type), count);
			table = LLVM::GlobalOp::create(b, generator.loc, table_type, true, LLVM::Linkage::Internal, "hemera.library_import_table",
				mlir::Attribute(), 8);
			mlir::OpBuilder::InsertionGuard initializing(b);
			b.setInsertionPointToStart(b.createBlock(&table.getInitializerRegion()));
			mlir::Value entries = LLVM::UndefOp::create(b, generator.loc, table_type);
			for (size_t i = 0; i < count; ++i) {
				const Generator::LinkedImport& each = generator.linked_imports[i];
				ConstantStruct entry(generator, import_type);
				entry.text("library", each.library);
				entry.text("name", text_of(each.declaration->name));
				entry.set("type_hash", [&](TypeInfo*) { return hash_value(generator, hashes[i + 1]); });
				entry.set("slot", [&](TypeInfo*) { return LLVM::AddressOfOp::create(b, generator.loc, each.slot).getResult(); });
				entries = insert(generator, entries, entry.whole, { static_cast<int64_t>(i) });
			}
			LLVM::ReturnOp::create(b, generator.loc, entries);
		}
		b.setInsertionPointToStart(b.createBlock(&generator.library_imports.getInitializerRegion()));
		ConstantStruct imports(generator, imports_type);
		imports.number("convention", LIBRARY_CONVENTION);
		if (count > 0) {
			imports.set("context_hash", [&](TypeInfo*) { return hash_value(generator, hashes[0]); });
		}
		imports.set("imports", [&](TypeInfo* field) {
			return view_value(generator, llvm_type(generator, field), count,
				table ? static_cast<mlir::Value>(LLVM::AddressOfOp::create(b, generator.loc, table)) : mlir::Value());
		});
		LLVM::ReturnOp::create(b, generator.loc, imports.whole);
	}

	// llvm.used, which keeps globals that nothing refers to, like Limine's requests, through linking.
	static void generate_used(Generator& generator) {
		if (generator.used.empty()) {
			return;
		}
		mlir::OpBuilder::InsertionGuard guard(generator.builder);
		generator.builder.setInsertionPointToEnd(generator.module.getBody());
		mlir::Type type = LLVM::LLVMArrayType::get(pointer_type(generator), generator.used.size());
		auto used = LLVM::GlobalOp::create(generator.builder, generator.loc, type, false, LLVM::Linkage::Appending, "llvm.used",
			mlir::Attribute());
		used.setSectionAttr(generator.builder.getStringAttr("llvm.metadata"));
		generator.builder.setInsertionPointToStart(generator.builder.createBlock(&used.getInitializerRegion()));
		mlir::Value list = LLVM::UndefOp::create(generator.builder, generator.loc, type);
		for (size_t i = 0; i < generator.used.size(); ++i) {
			list = insert(generator, list, LLVM::AddressOfOp::create(generator.builder, generator.loc, generator.used[i]),
				{ static_cast<int64_t>(i) });
		}
		LLVM::ReturnOp::create(generator.builder, generator.loc, list);
	}

	// The module's assembly, as the attribute translation turns into module-level assembly.
	static void finish_module(Generator& generator) {
		if (!generator.libraries.empty()) {
			std::vector<mlir::Attribute> names;
			for (const std::string& library : generator.libraries) {
				names.push_back(generator.builder.getStringAttr(library));
			}
			generator.module->setAttr(LIBRARIES_ATTRIBUTE, generator.builder.getArrayAttr(names));
		}
		if (generator.module_assembly.empty()) {
			return;
		}
		std::vector<mlir::Attribute> lines;
		const bool mach_o = ObjectFormatType::MachO == generator.options->object_format;
		for (const std::string& text : generator.module_assembly) {
			lines.push_back(generator.builder.getStringAttr(mach_o ? with_mach_o_names(text) : text));
		}
		generator.module->setAttr(LLVM::LLVMDialect::getModuleLevelAsmAttrName(), generator.builder.getArrayAttr(lines));
	}

	// ---------------------------------------------------------------------------------------------
	// base/compiler's functions, carried out by the compiler for compile-time code (docs/compilation.md)

	namespace {

		// A call to one of base/compiler's functions, with its arguments where the compiled code put them.
		struct Call {
			std::string_view name;
			uint8_t* result;
			uint8_t* const* arguments;
			size_t count;
			const uint8_t* context;
			std::string file;
			TypeInfoFunction const* type;
			ProgramInfo* program;
			const Options* options;
			CompileTimeData& data;
			/*
			 * While set, the lock on the build's memory, which data is in, held only to copy each worked-out value into
			 * it, so the work itself can run beside other targets'. Null when the caller holds it throughout.
			 */
			std::mutex* build_memory = nullptr;
			// Whether the build package started the run making the call (ServiceScope::build_started)
			bool build_started = false;
		};

		uint64_t read_u64(const uint8_t* at) {
			uint64_t value = 0;
			std::memcpy(&value, at, sizeof(value));
			return value;
		}

		std::string_view read_string(const uint8_t* at) {
			const char* text = reinterpret_cast<const char*>(read_u64(at + 8));
			return text != nullptr ? std::string_view(text, read_u64(at)) : std::string_view();
		}

		const TypeInfoStruct* struct_of(const TypeInfo* type) {
			const TypeInfo* base_type = get_base_type(type);
			return base_type != nullptr && TypeInfoVariant::STRUCT == base_type->variant ? static_cast<const TypeInfoStruct*>(base_type) : nullptr;
		}

		// What an optional result holds: none, or its value written by fill.
		void write_optional(Call& call, bool some, const std::function<void(uint8_t*, const TypeInfoStruct*)>& fill) {
			const TypeInfo* optional = call.type->output[0].type;
			auto union_type = static_cast<const TypeInfoUnion*>(get_base_type(optional));
			if (!some) {
				CompileTimeData::write_number_at(call.result, union_type->tag_type->size, union_type->none_index());
				return;
			}
			uint8_t* value = CompileTimeData::write_some_at(call.result, optional);
			fill(value, struct_of(union_type->variants[union_type->value_index()].types[0]));
		}

		// A SourceCodeLocation record's fields.
		void write_location(CompileTimeData& data, uint8_t* at, const TypeInfo* location_type, std::string_view file, uint32_t line,
			uint16_t column) {

			const TypeInfoStruct* layout = struct_of(location_type);
			data.write_text(at, layout, "file_path", file);
			data.write_number(at, layout, "line", line);
			data.write_number(at, layout, "column", column);
		}

		void write_location_field(CompileTimeData& data, uint8_t* record, const TypeInfoStruct* layout, std::string_view file,
			const ast::Node* node) {

			size_t offset = 0;
			const TypeInfo* field_type = nullptr;
			if (CompileTimeData::find_field(layout, "location", offset, field_type)) {
				write_location(data, record + offset, field_type, file, node != nullptr ? node->value.line_number : 1,
					node != nullptr ? node->value.column_number : uint16_t(1));
			}
		}

		// A view field of records, each written by fill, count of them.
		void write_records(CompileTimeData& data, uint8_t* record, const TypeInfoStruct* layout, std::string_view field, size_t count,
			const std::function<void(uint8_t*, const TypeInfoStruct*, size_t)>& fill) {

			size_t offset = 0;
			const TypeInfo* field_type = nullptr;
			if (!CompileTimeData::find_field(layout, field, offset, field_type) || count == 0) {
				return;
			}
			const TypeInfo* element = static_cast<const TypeInfoArray*>(get_base_type(field_type))->element_type;
			uint8_t* elements = data.allocate(element->size * count, std::max<size_t>(element->alignment, 1));
			for (size_t i = 0; i < count; ++i) {
				fill(elements + i * element->size, struct_of(element), i);
			}
			CompileTimeData::write_view_at(record + offset, elements, count);
		}

		std::string declaration_file(Declaration* declaration) {
			return file_path_of(declaration->package_path, declaration->file_name);
		}

		// The front end's package at a canonical path.
		hemera::PackageInfo* package_at(ProgramInfo* program, std::string_view path) {
			std::scoped_lock<std::mutex> lock(program->packages_mutex);
			auto iter = program->packages.find(intern(std::string(path)));
			return iter != program->packages.end() ? iter->second : nullptr;
		}

		// A package's top-level declarations, by name, without instances of generics.
		std::vector<Declaration*> declarations_of(ProgramInfo* program, std::string_view path) {
			std::vector<Declaration*> result;
			InternedString package_path = intern(std::string(path));
			std::scoped_lock<std::mutex> lock(program->names.mutex);
			for (const auto& [key, declaration] : program->names.declarations) {
				if (key.first != nullptr && *key.first == *package_path && declaration->generic == nullptr) {
					result.push_back(declaration);
				}
			}
			sort_by_name(result);
			return result;
		}

		bool is_constant(Declaration* declaration) {
			return DeclarationKind::VALUE == declaration->kind && declaration->type_value == nullptr && declaration->checked != nullptr;
		}

		bool is_type(Declaration* declaration) {
			return declaration->type_value != nullptr && DeclarationKind::FUNCTION != declaration->kind;
		}

		/*
		 * Values for reflection, worked out in one run: each item's type and a copy of its value in the compile-time
		 * data, or a null value for one that can't be worked out, or kept, like one holding a function. An item
		 * without a type isn't run. Each is kept by its key, so it only runs once however often it's asked for.
		 */
		std::vector<std::pair<const TypeInfo*, const uint8_t*>> worked_out(Call& call, const std::vector<const void*>& keys,
			std::vector<CompileTimeItem> items) {

			std::vector<std::pair<const TypeInfo*, const uint8_t*>> result(keys.size(), { nullptr, nullptr });
			if (keys.empty()) {
				return result;
			}
			// The ones worked out already
			std::vector<bool> known(keys.size(), false);
			{
				std::scoped_lock<std::mutex> lock(call.data.constant_values_mutex);
				for (size_t i = 0; i < keys.size(); ++i) {
					auto found = call.data.constant_values.find(keys[i]);
					if (found != call.data.constant_values.end()) {
						result[i] = found->second;
						known[i] = true;
					}
				}
			}
			// What's worked out now is kept for next time, values or not
			auto remember = [&]() {
				std::scoped_lock<std::mutex> lock(call.data.constant_values_mutex);
				for (size_t i = 0; i < keys.size(); ++i) {
					if (!known[i]) {
						call.data.constant_values[keys[i]] = result[i];
					}
				}
			};
			std::vector<CompileTimeValue> values(keys.size());
			// Whether each value could be kept: one holding a function, say, can't, and is left out
			std::unique_ptr<bool[]> kept(new bool[keys.size()]());
			std::vector<CompileTimeItem> running;
			std::vector<size_t> positions;
			for (size_t i = 0; i < keys.size(); ++i) {
				if (known[i] || items[i].type == nullptr) {
					continue;
				}
				result[i].first = items[i].type;
				running.push_back(items[i]);
				running.back().result = &values[i];
				running.back().captured = &kept[i];
				positions.push_back(i);
			}
			if (running.empty()) {
				remember();
				return result;
			}
			// All at once, or if that fails, each half, and so on down, leaving out what can't be worked out
			auto run = [&](std::vector<CompileTimeItem>& batch) {
				mlir::ModuleOp scratch = mlir::ModuleOp::create(mlir::UnknownLoc::get(call.program->context), "constants");
				bool ran = false;
				{
					Generator generator(call.program, scratch);
					generator.options = call.options;
					generator.input_package = intern(call.options->input.string());
					// A value that can't leave compile time, like a function, is left out without a word
					generator.collecting = true;
					ran = run_items(generator, batch, nullptr, true) && !generator.failed;
				}
				scratch.erase();
				return ran;
			};
			std::function<void(size_t, size_t)> run_range = [&](size_t from, size_t to) {
				std::vector<CompileTimeItem> batch(running.begin() + static_cast<std::ptrdiff_t>(from), running.begin() + static_cast<std::ptrdiff_t>(to));
				if (run(batch)) {
					for (size_t j = from; j < to; ++j) {
						if (kept[positions[j]]) {
							std::unique_lock<std::mutex> copying;
							if (call.build_memory != nullptr) {
								copying = std::unique_lock<std::mutex>(*call.build_memory);
							}
							result[positions[j]].second = call.data.copy_value(result[positions[j]].first, values[positions[j]]);
						}
					}
				}
				else if (to - from > 1) {
					run_range(from, from + (to - from) / 2);
					run_range(from + (to - from) / 2, to);
				}
			};
			run_range(0, running.size());
			remember();
			return result;
		}

		/*
		 * The type reflection gives a constant: its own, or an untyped one's default. Null for one initialized
		 * outside the program, or with no type to give.
		 */
		TypeInfo* constant_type(const Declaration* constant) {
			if (constant->externally_initialized) {
				return nullptr;
			}
			TypeInfo* type = constant->value_type;
			if (type == nullptr) {
				type = Untyped::INTEGER == constant->untyped ? BUILTIN_int : Untyped::FLOAT == constant->untyped ? BUILTIN_f64
					: Untyped::STRING == constant->untyped ? BUILTIN_string : Untyped::BOOLEAN == constant->untyped ? BUILTIN_bool
					: Untyped::CHARACTER == constant->untyped ? BUILTIN_char : nullptr;
			}
			return type;
		}

		/*
		 * Constants' values, worked out in one run: each one's type (constant_type) and a copy of its value in the
		 * compile-time data. Values that can't be worked out are left null.
		 */
		std::vector<std::pair<const TypeInfo*, const uint8_t*>> constant_values(Call& call, const std::vector<Declaration*>& constants) {
			std::vector<const void*> keys;
			std::vector<CompileTimeItem> items;
			for (Declaration* constant : constants) {
				keys.push_back(constant);
				items.push_back(CompileTimeItem{ definition_value(constant->node), constant_type(constant), constant->checked.get(), constant, nullptr });
			}
			return worked_out(call, keys, std::move(items));
		}

		/*
		 * Constants' types without their values, for a program whose code never names PackageInfo.constants
		 * (ProgramInfo::names_package_constants): each value is left null, as one that can't be worked out is.
		 */
		std::vector<std::pair<const TypeInfo*, const uint8_t*>> constant_types(const std::vector<Declaration*>& constants) {
			std::vector<std::pair<const TypeInfo*, const uint8_t*>> types;
			types.reserve(constants.size());
			for (Declaration* constant : constants) {
				types.emplace_back(constant_type(constant), nullptr);
			}
			return types;
		}

		/*
		 * Whether a default, as checked, is the same every time, so reflection can give its value: not
		 * #caller_location, the context, or a call, which may give something else each time.
		 */
		bool constant_default(const ast::Node* node, const CheckedBody& checked) {
			if ((ast::NodeType::DIRECTIVE == node->node_type && is_text(node->value.value, "#caller_location"))
				|| (ast::NodeType::IDENTIFIER == node->node_type && is_text(node->value.value, "context"))) {
				return false;
			}
			auto found = checked.nodes.find(node);
			if (found != checked.nodes.end() && found->second.called != nullptr) {
				return false;
			}
			for (const ast::Node* child : node->children) {
				if (!constant_default(child, checked)) {
					return false;
				}
			}
			return true;
		}

		/*
		 * Functions' parameters' defaults that are constant, worked out in one run, each kept by its default's node:
		 * a function's own, checked with its body, or one from a function type it states, checked on its own.
		 */
		void work_out_defaults(Call& call, const std::vector<Declaration*>& functions) {
			std::vector<const void*> keys;
			std::vector<CompileTimeItem> items;
			for (Declaration* function : functions) {
				auto type = static_cast<TypeInfoFunction const*>(function->value_type);
				if (type == nullptr || DeclarationKind::FUNCTION != function->kind) {
					continue;
				}
				for (const FunctionInput& input : type->input) {
					if (input.default_value == nullptr) {
						continue;
					}
					std::shared_ptr<CheckedBody> own;
					CheckedBody* checked = nullptr;
					if (input.default_in_body) {
						checked = function->checked.get();
					}
					else {
						std::scoped_lock<std::mutex> lock(call.program->names.type_defaults_mutex);
						auto found = call.program->names.type_defaults.find(input.default_value);
						if (found != call.program->names.type_defaults.end()) {
							own = found->second;
							checked = own.get();
						}
					}
					// Not checked yet, like a function compile-time code asks about before its body is: left for later
					if (checked == nullptr) {
						continue;
					}
					const bool constant = checked->nodes.contains(input.default_value) && constant_default(input.default_value, *checked);
					keys.push_back(input.default_value);
					items.push_back(CompileTimeItem{ input.default_value, constant ? input.type : nullptr, checked, function, nullptr });
				}
			}
			worked_out(call, keys, std::move(items));
		}

		// A default work_out_defaults worked out: its value, or null for one that isn't constant, or wasn't worked out.
		const uint8_t* default_value(Call& call, const ast::Node* node) {
			std::scoped_lock<std::mutex> lock(call.data.constant_values_mutex);
			auto found = call.data.constant_values.find(node);
			return found != call.data.constant_values.end() ? found->second.second : nullptr;
		}

		std::optional<Documentation> declaration_documentation(Declaration* declaration);
		void write_documentation(CompileTimeData& data, uint8_t* record, const TypeInfoStruct* layout, std::string_view field,
			const std::optional<Documentation>& documentation);

		void write_constant(Call& call, uint8_t* record, const TypeInfoStruct* layout, Declaration* constant, const TypeInfo* type,
			const uint8_t* value) {

			call.data.write_text(record, layout, "name", text_of(constant->name));
			call.data.write_type(record, layout, "type", type);
			call.data.write_any(record, layout, "value", value, value != nullptr ? type : nullptr);
			write_location_field(call.data, record, layout, declaration_file(constant), constant->node);
			write_documentation(call.data, record, layout, "documentation", declaration_documentation(constant));
		}

		// A function's FunctionInfo: its signature, and what its checked body calls and uses.
		// A declaration's documentation, in a Documentation field of record.
		void write_documentation(CompileTimeData& data, uint8_t* record, const TypeInfoStruct* layout, std::string_view field,
			const std::optional<Documentation>& documentation) {

			size_t offset = 0;
			const TypeInfo* field_type = nullptr;
			if (!documentation.has_value() || !CompileTimeData::find_field(layout, field, offset, field_type)) {
				return;
			}
			uint8_t* at = record + offset;
			const TypeInfoStruct* fields = struct_of(field_type);
			data.write_text(at, fields, "brief", documentation->brief);
			data.write_text(at, fields, "details", documentation->details);
			write_records(data, at, fields, "tags", documentation->tags.size(), [&](uint8_t* tag_at, const TypeInfoStruct* tag, size_t i) {
				data.write_text(tag_at, tag, "tag", documentation->tags[i].tag);
				data.write_text(tag_at, tag, "name", documentation->tags[i].name);
				data.write_text(tag_at, tag, "text", documentation->tags[i].text);
			});
		}

		// The first node named name under node, itself included, in the order they're written.
		const ast::Node* first_named(const ast::Node* node, std::string_view name) {
			if (node == nullptr) {
				return nullptr;
			}
			if (ast::NodeType::IDENTIFIER == node->node_type && node->value.value != nullptr && std::string_view(*node->value.value) == name) {
				return node;
			}
			for (const ast::Node* child : node->children) {
				if (const ast::Node* found = first_named(child, name)) {
					return found;
				}
			}
			return nullptr;
		}

		// A type's fields', enum members' or union variants' documentation, each found by its name in its declaration.
		void write_member_documentation(CompileTimeData& data, uint8_t* record, const TypeInfoStruct* layout, Declaration* declaration) {
			const TypeInfo* type = declaration->type_value;
			std::vector<std::string> names;
			if (type != nullptr && TypeInfoVariant::STRUCT == type->variant) {
				for (const StructMember& member : static_cast<const TypeInfoStruct*>(type)->members) {
					names.push_back(text_of(member.name));
				}
			}
			else if (type != nullptr && TypeInfoVariant::ENUM == type->variant) {
				for (InternedString member : static_cast<const TypeInfoEnum*>(type)->members) {
					names.push_back(text_of(member));
				}
			}
			else if (type != nullptr && TypeInfoVariant::UNION == type->variant) {
				for (const UnionVariant& variant : static_cast<const TypeInfoUnion*>(type)->variants) {
					names.push_back(text_of(variant.name));
				}
			}
			const ast::Node* value = definition_value(declaration->node);
			const std::string file = declaration_file(declaration);
			std::vector<std::pair<std::string, Documentation>> documented;
			for (const std::string& name : names) {
				const ast::Node* found = first_named(value, name);
				if (found == nullptr) {
					continue;
				}
				std::optional<Documentation> documentation = documentation_at(file, found->value.line_number, found->value.column_number);
				if (documentation.has_value()) {
					documented.emplace_back(name, std::move(*documentation));
				}
			}
			write_records(data, record, layout, "members", documented.size(), [&](uint8_t* at, const TypeInfoStruct* member, size_t i) {
				data.write_text(at, member, "name", documented[i].first);
				write_documentation(data, at, member, "documentation", documented[i].second);
			});
		}

		// A declaration's documentation comment, by where its name is.
		std::optional<Documentation> declaration_documentation(Declaration* declaration) {
			// Its name: the DEFINITION's first child
			const ast::Node* name = declaration->node;
			if (name != nullptr && ast::NodeType::DEFINITION == name->node_type && !name->children.empty()) {
				name = name->children[0];
			}
			if (name == nullptr) {
				return std::nullopt;
			}
			return documentation_at(declaration_file(declaration), name->value.line_number, name->value.column_number);
		}

		void write_function(Call& call, uint8_t* record, const TypeInfoStruct* layout, Declaration* function) {
			CompileTimeData& data = call.data;
			auto type = static_cast<TypeInfoFunction const*>(function->value_type);
			/*
			 * A function of this program not resolved yet: what's written is partial, and the run waits for it. A
			 * generic's own declaration is resolved without a type, as only its instances have one
			 */
			if (type == nullptr && service_scope != nullptr && call.program == service_scope->program) {
				std::scoped_lock<std::mutex> lock(call.program->names.mutex);
				if (!function->resolved && !function->failed) {
					service_scope->unresolved.push_back(function);
				}
			}
			const std::string file = declaration_file(function);
			const std::optional<Documentation> documentation = declaration_documentation(function);
			write_documentation(data, record, layout, "documentation", documentation);
			data.write_text(record, layout, "package", text_of(function->package_path));
			data.write_text(record, layout, "name", text_of(function->name));
			write_location_field(data, record, layout, file, function->node);
			data.write_number(record, layout, "is_exported", has_name_directive(function, "#export"));
			data.write_number(record, layout, "is_test", has_name_directive(function, "#test"));
			data.write_text(record, layout, "test_cases", test_cases_of(function));
			// Each tag as the code that names it, for a runner's table to put where the test is
			const std::vector<const ast::Node*> tags = service_scope != nullptr ? test_tags_of(function) : std::vector<const ast::Node*>{};
			write_records(data, record, layout, "test_tags", tags.size(), [&](uint8_t* at, const TypeInfoStruct* code, size_t i) {
				// A Code this run made, as keep_code does
				service_scope->codes.push_back(tags[i]);
				data.write_number(at, code, "handle", service_scope->codes.size());
			});
			data.write_number(record, layout, "has_body", function_body(function) != nullptr);
			if (type == nullptr) {
				return;
			}
			data.write_number(record, layout, "never_returns", type->never_returns);
			data.write_type(record, layout, "type", type);
			// An instance's type parameters, as its generic writes them, each with its argument; not its value ones
			std::vector<std::pair<std::string, const TypeInfo*>> bindings;
			const ast::Node* generic = function->generic != nullptr ? generic_node(function->generic) : nullptr;
			if (generic != nullptr) {
				size_t index = 0;
				for (const ast::Node* child : generic->children) {
					if (ast::NodeType::GENERIC_TAG != child->node_type) {
						continue;
					}
					for (const ast::Node* parameter : child->children) {
						const bool named = ast::NodeType::COLON == parameter->node_type && !parameter->children.empty();
						if (index < function->generic_arguments.size() && function->generic_arguments[index] != nullptr) {
							bindings.emplace_back(text_of(named ? parameter->children[0]->value.value : parameter->value.value),
								function->generic_arguments[index]);
						}
						++index;
					}
				}
			}
			write_records(data, record, layout, "generic_bindings", bindings.size(), [&](uint8_t* at, const TypeInfoStruct* binding, size_t i) {
				data.write_text(at, binding, "original_name", bindings[i].first);
				data.write_type(at, binding, "value", bindings[i].second);
			});
			work_out_defaults(call, { function });
			write_records(data, record, layout, "parameters", type->input.size(), [&](uint8_t* at, const TypeInfoStruct* parameter, size_t i) {
				const FunctionInput& input = type->input[i];
				data.write_text(at, parameter, "name", text_of(input.name));
				data.write_type(at, parameter, "type", input.type);
				data.write_number(at, parameter, "is_escaping", input.is_escaping);
				data.write_number(at, parameter, "is_varargs", input.is_varargs);
				if (documentation.has_value() && input.name != nullptr) {
					if (const DocumentationTag* tag = documentation->tag_named("param", *input.name)) {
						data.write_text(at, parameter, "documentation", tag->text);
					}
				}
				// Its default's value when it's constant, from work_out_defaults; None otherwise
				size_t offset = 0;
				const TypeInfo* field_type = nullptr;
				if (CompileTimeData::find_field(parameter, "default_value", offset, field_type)) {
					const uint8_t* value = input.default_value != nullptr ? default_value(call, input.default_value) : nullptr;
					if (value != nullptr) {
						data.write_any_at(CompileTimeData::write_some_at(at + offset, field_type), value, input.type);
					}
					else {
						auto optional = static_cast<const TypeInfoUnion*>(get_base_type(field_type));
						CompileTimeData::write_number_at(at + offset, optional->tag_type->size, optional->none_index());
					}
				}
			});
			std::vector<std::string> result_names;
			for (const FunctionOutput& each : type->output) {
				result_names.push_back(each.name != nullptr ? text_of(each.name) : std::string());
			}
			const std::vector<std::string> results = documentation.has_value() ? result_documentation(*documentation, result_names)
				: std::vector<std::string>(result_names.size());
			write_records(data, record, layout, "return_values", type->output.size(), [&](uint8_t* at, const TypeInfoStruct* output, size_t i) {
				data.write_type(at, output, "type", type->output[i].type);
				if (i < results.size()) {
					data.write_text(at, output, "documentation", results[i]);
				}
				size_t offset = 0;
				const TypeInfo* field_type = nullptr;
				if (CompileTimeData::find_field(output, "name", offset, field_type)) {
					if (type->output[i].name != nullptr) {
						data.write_text_at(CompileTimeData::write_some_at(at + offset, field_type), text_of(type->output[i].name));
					}
					else {
						auto optional = static_cast<const TypeInfoUnion*>(get_base_type(field_type));
						CompileTimeData::write_number_at(at + offset, optional->tag_type->size, optional->none_index());
					}
				}
			});
			// What the body calls and uses, in source order
			std::vector<std::pair<const ast::Node*, const CheckedNode*>> nodes;
			if (function->checked != nullptr) {
				for (const auto& [node, found] : function->checked->nodes) {
					// Not a named result's local, whose key is its entry in the function's type
					if (function->checked->is_node(node)) {
						nodes.emplace_back(node, &found);
					}
				}
			}
			std::sort(nodes.begin(), nodes.end(), [](const auto& a, const auto& b) {
				return std::make_pair(a.first->value.line_number, a.first->value.column_number)
					< std::make_pair(b.first->value.line_number, b.first->value.column_number);
			});
			std::vector<std::pair<const ast::Node*, const CheckedNode*>> calls;
			std::vector<std::pair<const ast::Node*, const TypeInfo*>> used;
			std::set<const TypeInfo*> seen;
			for (const auto& [node, found] : nodes) {
				// A call is recorded at its name and at its (: one, at the name
				const bool repeated = ast::NodeType::PAREN_GROUP == node->node_type && !calls.empty()
					&& calls.back().second->called == found->called && calls.back().second->called_declaration == found->called_declaration
					&& calls.back().first->value.line_number == node->value.line_number;
				if (found->called != nullptr && !repeated) {
					calls.emplace_back(node, found);
				}
				if (ValueKind::VALUE == found->kind && found->type != nullptr && seen.insert(get_base_type_or_alias(found->type)).second) {
					used.emplace_back(node, found->type);
				}
			}
			write_records(data, record, layout, "calls", calls.size(), [&](uint8_t* at, const TypeInfoStruct* call_layout, size_t i) {
				Declaration* called = calls[i].second->called_declaration;
				if (called != nullptr) {
					data.write_text(at, call_layout, "package_path", text_of(called->package_path));
					data.write_text(at, call_layout, "name", text_of(called->name));
				}
				data.write_type(at, call_layout, "type", calls[i].second->called);
				write_location_field(data, at, call_layout, file, calls[i].first);
			});
			write_records(data, record, layout, "used_types", used.size(), [&](uint8_t* at, const TypeInfoStruct* use, size_t i) {
				data.write_type(at, use, "type", used[i].second);
				write_location_field(data, at, use, file, used[i].first);
			});
			std::vector<std::pair<const ast::Node*, const TypeInfo*>> discards;
			if (function->checked != nullptr) {
				for (const auto& [node, discarded] : function->checked->discards) {
					discards.emplace_back(node, discarded);
				}
			}
			std::sort(discards.begin(), discards.end(), [](const auto& a, const auto& b) {
				return std::make_pair(a.first->value.line_number, a.first->value.column_number)
					< std::make_pair(b.first->value.line_number, b.first->value.column_number);
			});
			write_records(data, record, layout, "discards", discards.size(), [&](uint8_t* at, const TypeInfoStruct* use, size_t i) {
				data.write_type(at, use, "type", discards[i].second);
				write_location_field(data, at, use, file, discards[i].first);
			});
		}

		// Constants' types and values, worked out already: constant_values's, for many packages at once.
		using KnownConstants = std::unordered_map<Declaration*, std::pair<const TypeInfo*, const uint8_t*>>;

		// A package's top-level constants, the ones a PackageInfo describes.
		std::vector<Declaration*> constants_of(ProgramInfo* program, const std::string& path) {
			std::vector<Declaration*> constants;
			for (Declaration* declaration : declarations_of(program, path)) {
				if (DeclarationKind::FUNCTION != declaration->kind && !is_type(declaration) && is_constant(declaration)) {
					constants.push_back(declaration);
				}
			}
			return constants;
		}

		/*
		 * A package's PackageInfo. With with_values, its constants' values are worked out, or taken from known when
		 * given, which saves a compile-time run for each package when describing many; without, as for a reader
		 * that never names PackageInfo.constants, each constant's value is left null.
		 */
		void write_package(Call& call, uint8_t* record, const TypeInfoStruct* layout, hemera::PackageInfo* package,
			bool with_values, const KnownConstants* known = nullptr) {
			CompileTimeData& data = call.data;
			const std::string path = text_of(package->full_path);
			data.write_text(record, layout, "name", text_of(package->self_reported_name));
			data.write_text(record, layout, "path", path);
			// Each file, by its path, in order
			std::vector<std::pair<std::string, FileInfo*>> files;
			{
				std::scoped_lock<std::mutex> lock(package->files_mutex);
				for (const auto& [name, file] : package->files) {
					files.emplace_back(file_path_of(package->full_path, name), file);
				}
			}
			std::sort(files.begin(), files.end());
			auto file_names = reinterpret_cast<uint8_t*>(data.allocate(16 * std::max<size_t>(files.size(), 1), 8));
			for (size_t i = 0; i < files.size(); ++i) {
				data.write_text_at(file_names + i * 16, files[i].first);
			}
			data.write_view(record, layout, "files", files.empty() ? nullptr : file_names, files.size());
			// The package statement, which is at the top of the first file
			size_t offset = 0;
			const TypeInfo* field_type = nullptr;
			if (!files.empty() && CompileTimeData::find_field(layout, "location", offset, field_type)) {
				write_location(data, record + offset, field_type, files[0].first, 1, 1);
			}
			std::vector<std::pair<std::string, ImportInfo*>> imports;
			for (const auto& [file_path, file] : files) {
				std::scoped_lock<std::mutex> lock(file->imports_mutex);
				for (ImportInfo* import : file->imports) {
					imports.emplace_back(file_path, import);
				}
			}
			write_records(data, record, layout, "imports", imports.size(), [&](uint8_t* at, const TypeInfoStruct* import_layout, size_t i) {
				ImportInfo* import = imports[i].second;
				data.write_text(at, import_layout, "path", text_of(import->resolved_path));
				data.write_text(at, import_layout, "alias", text_of(import->alias != nullptr ? import->alias : import->name));
				// The text of its from literal, without the quotes
				data.write_text(at, import_layout, "from", import->location != nullptr ? literal_text(import->location) : std::string());
				write_location_field(data, at, import_layout, imports[i].first, import->node);
			});
			std::vector<Declaration*> functions;
			std::vector<Declaration*> constants;
			std::vector<Declaration*> types;
			for (Declaration* declaration : declarations_of(call.program, path)) {
				if (DeclarationKind::FUNCTION == declaration->kind) {
					functions.push_back(declaration);
				}
				else if (is_type(declaration)) {
					types.push_back(declaration);
				}
				else if (is_constant(declaration)) {
					constants.push_back(declaration);
				}
			}
			// Their constant defaults worked out in one run
			work_out_defaults(call, functions);
			write_records(data, record, layout, "functions", functions.size(), [&](uint8_t* at, const TypeInfoStruct* function_layout, size_t i) {
				write_function(call, at, function_layout, functions[i]);
			});
			std::vector<std::pair<const TypeInfo*, const uint8_t*>> values;
			if (!with_values) {
				values = constant_types(constants);
			}
			else if (known != nullptr) {
				for (Declaration* constant : constants) {
					auto found = known->find(constant);
					values.push_back(found != known->end() ? found->second : std::make_pair(nullptr, nullptr));
				}
			}
			else {
				values = constant_values(call, constants);
			}
			write_records(data, record, layout, "constants", constants.size(), [&](uint8_t* at, const TypeInfoStruct* constant_layout, size_t i) {
				write_constant(call, at, constant_layout, constants[i], values[i].first, values[i].second);
			});
			write_records(data, record, layout, "types", types.size(), [&](uint8_t* at, const TypeInfoStruct* type_layout, size_t i) {
				data.write_text(at, type_layout, "name", text_of(types[i]->name));
				data.write_type(at, type_layout, "type", types[i]->type_value);
				write_location_field(data, at, type_layout, declaration_file(types[i]), types[i]->node);
				write_documentation(data, at, type_layout, "documentation", declaration_documentation(types[i]));
				write_member_documentation(data, at, type_layout, types[i]);
			});
		}

		// The package the calling file imports as import_name, by its alias or name.
		hemera::PackageInfo* imported(Call& call, std::string_view import_name) {
			for (const auto& [path, package] : call.program->packages) {
				std::scoped_lock<std::mutex> lock(package->files_mutex);
				for (const auto& [name, file] : package->files) {
					if (file_path_of(package->full_path, name) != call.file) {
						continue;
					}
					std::scoped_lock<std::mutex> imports_lock(file->imports_mutex);
					for (ImportInfo* import : file->imports) {
						InternedString local = import->alias != nullptr ? import->alias : import->name;
						if (local != nullptr && std::string_view(*local) == import_name && import->resolved_path != nullptr) {
							return package_at(call.program, text_of(import->resolved_path));
						}
					}
				}
			}
			return nullptr;
		}

		// The package a PackageInfo record describes.
		std::string_view package_path_of(Call& call, const uint8_t* package_record) {
			const TypeInfoStruct* layout = call.data.compiler_struct("PackageInfo");
			size_t offset = 0;
			const TypeInfo* field_type = nullptr;
			if (package_record == nullptr || layout == nullptr || !CompileTimeData::find_field(layout, "path", offset, field_type)) {
				return std::string_view();
			}
			return read_string(package_record + offset);
		}

		Declaration* declared(Call& call, std::string_view path, std::string_view name) {
			std::scoped_lock<std::mutex> lock(call.program->names.mutex);
			auto iter = call.program->names.declarations.find(std::make_pair(intern(std::string(path)), intern(std::string(name))));
			if (iter != call.program->names.declarations.end()) {
				return iter->second;
			}
			// An instance of a generic, by the name a FunctionCall gives it, like swap[int]
			for (const auto& [key, instance] : call.program->names.instances) {
				if (std::string_view(*instance->name) == name && std::string_view(*instance->package_path) == path) {
					return instance;
				}
			}
			return nullptr;
		}

		/*
		 * constant first, then every other package's top-level constant of the same name in call's program, which
		 * find_constant works out with it: code that asks one package for a constant by name, like a tier each
		 * package declares, tends to ask the others too, and one run for them all costs about what one run for each does.
		 */
		std::vector<Declaration*> alike_constants(Call& call, Declaration* constant) {
			std::vector<Declaration*> alike{ constant };
			std::scoped_lock<std::mutex> lock(call.program->names.mutex);
			for (const auto& [path, package] : call.program->packages) {
				auto found = call.program->names.declarations.find(std::make_pair(path, constant->name));
				if (found != call.program->names.declarations.end() && found->second != constant && is_constant(found->second)) {
					alike.push_back(found->second);
				}
			}
			return alike;
		}

		// A SourceCodeLocation argument's file, line and column.
		void read_location(Call& call, size_t index, std::string& file, uint32_t& line, uint16_t& column) {
			const TypeInfoStruct* layout = struct_of(call.type->input[index].type);
			const uint8_t* at = call.arguments[index];
			size_t offset = 0;
			const TypeInfo* field_type = nullptr;
			if (CompileTimeData::find_field(layout, "file_path", offset, field_type)) {
				file = std::string(read_string(at + offset));
			}
			if (CompileTimeData::find_field(layout, "line", offset, field_type)) {
				line = static_cast<uint32_t>(read_u64(at + offset) & 0xffffffff);
			}
			if (CompileTimeData::find_field(layout, "column", offset, field_type)) {
				column = static_cast<uint16_t>(read_u64(at + offset) & 0xffff);
			}
		}

		// Reading a record's fields, as its type lays them out.
		const uint8_t* field_at(const uint8_t* record, const TypeInfoStruct* layout, std::string_view field, const TypeInfo*& type) {
			size_t offset = 0;
			type = nullptr;
			return CompileTimeData::find_field(layout, field, offset, type) ? record + offset : nullptr;
		}

		std::string read_text(const uint8_t* record, const TypeInfoStruct* layout, std::string_view field) {
			const TypeInfo* type = nullptr;
			const uint8_t* at = field_at(record, layout, field, type);
			return at != nullptr ? std::string(read_string(at)) : std::string();
		}

		uint64_t read_number(const uint8_t* record, const TypeInfoStruct* layout, std::string_view field) {
			const TypeInfo* type = nullptr;
			const uint8_t* at = field_at(record, layout, field, type);
			if (at == nullptr) {
				return 0;
			}
			uint64_t value = 0;
			std::memcpy(&value, at, std::min<size_t>(type->size, sizeof(value)));
			return value;
		}

		// An enum field's member, by name.
		std::string read_member(const uint8_t* record, const TypeInfoStruct* layout, std::string_view field) {
			const TypeInfo* type = nullptr;
			const uint8_t* at = field_at(record, layout, field, type);
			if (at == nullptr) {
				return std::string();
			}
			auto enumeration = static_cast<const TypeInfoEnum*>(get_base_type(type));
			uint64_t value = 0;
			std::memcpy(&value, at, std::min<size_t>(type->size, sizeof(value)));
			for (size_t i = 0; i < enumeration->members.size(); ++i) {
				if (enumeration->values[i] == value) {
					return text_of(enumeration->members[i]);
				}
			}
			return std::string();
		}

		// A dynamic array or view field of records with two string fields, like TargetSetting's name and value.
		std::vector<std::pair<std::string, std::string>> read_pairs(const uint8_t* record, const TypeInfoStruct* layout,
			std::string_view field, std::string_view first, std::string_view second) {

			std::vector<std::pair<std::string, std::string>> result;
			const TypeInfo* type = nullptr;
			const uint8_t* at = field_at(record, layout, field, type);
			if (at == nullptr) {
				return result;
			}
			const TypeInfoStruct* element = struct_of(static_cast<const TypeInfoArray*>(get_base_type(type))->element_type);
			const uint8_t* elements = reinterpret_cast<const uint8_t*>(read_u64(at + 8));
			for (uint64_t i = 0; i < read_u64(at) && elements != nullptr; ++i) {
				const uint8_t* each = elements + i * element->size;
				result.emplace_back(read_text(each, element, first), read_text(each, element, second));
			}
			return result;
		}

		// A compiler.BuildOptions value.
		void read_build_options(const uint8_t* record, const TypeInfoStruct* layout, BuildTarget& target) {
			target.name = read_text(record, layout, "name");
			target.root = read_text(record, layout, "root");
			target.output_path = read_text(record, layout, "output_path");
			target.entry = read_text(record, layout, "entry");
			target.test = read_number(record, layout, "test") != 0;
			target.test_filter = read_text(record, layout, "test_filter");
			target.test_tags = read_text(record, layout, "test_tags");
			target.test_seed = read_number(record, layout, "test_seed");
			target.test_seeded = read_number(record, layout, "test_seeded") != 0;
			target.test_runs = read_number(record, layout, "test_runs");
			target.settings = read_pairs(record, layout, "settings", "name", "value");
			target.package_paths = read_pairs(record, layout, "package_paths", "location", "path");
			target.allowed_warnings = read_text(record, layout, "allowed_warnings");
			target.denied_warnings = read_text(record, layout, "denied_warnings");
			const TypeInfo* type = nullptr;
			// Each LinkedLibrary: a target, or a package's folder and a file
			if (const uint8_t* at = field_at(record, layout, "libraries", type)) {
				const TypeInfoStruct* element = struct_of(static_cast<const TypeInfoArray*>(get_base_type(type))->element_type);
				const uint8_t* elements = reinterpret_cast<const uint8_t*>(read_u64(at + 8));
				for (uint64_t i = 0; i < read_u64(at) && elements != nullptr; ++i) {
					const uint8_t* each = elements + i * element->size;
					target.libraries.push_back({ read_text(each, element, "target"), read_text(each, element, "root"),
						read_text(each, element, "file") });
				}
			}
			if (const uint8_t* backend = field_at(record, layout, "backend_options", type)) {
				target.optimization_level = read_member(backend, struct_of(type), "optimization_level");
				target.debug_info = read_number(backend, struct_of(type), "debug_info") != 0;
			}
			target.configuration = read_member(record, layout, "configuration");
			if (const uint8_t* options = field_at(record, layout, "target_options", type)) {
				const TypeInfoStruct* target_layout = struct_of(type);
				target.architecture = read_member(options, target_layout, "architecture");
				target.os = read_member(options, target_layout, "os");
				target.output_type = read_member(options, target_layout, "output_type");
				target.cpu = read_text(options, target_layout, "cpu");
				target.cpu_features = read_text(options, target_layout, "cpu_features");
				target.code_model = read_member(options, target_layout, "code_model");
				target.relocation_model = read_member(options, target_layout, "relocation_model");
				target.red_zone = read_number(options, target_layout, "red_zone") != 0;
				target.address_zero_is_memory = read_number(options, target_layout, "address_zero_is_memory") != 0;
				target.control_flow_integrity = read_number(options, target_layout, "control_flow_integrity") != 0;
				target.coverage = read_number(options, target_layout, "coverage") != 0;
				target.model_checked = read_number(options, target_layout, "model_checked") != 0;
				target.linker_script = read_text(options, target_layout, "linker_script");
				const TypeInfo* paths_type = nullptr;
				if (const uint8_t* paths = field_at(options, target_layout, "library_paths", paths_type)) {
					const uint8_t* elements = reinterpret_cast<const uint8_t*>(read_u64(paths + 8));
					for (uint64_t i = 0; i < read_u64(paths) && elements != nullptr; ++i) {
						// Each a string, 16 bytes (docs/types.md, Memory Layout)
						target.library_paths.emplace_back(read_string(elements + i * 16));
					}
				}
				target.linker = read_text(options, target_layout, "linker");
				target.startup_code = read_number(options, target_layout, "startup_code") != 0;
				target.stack_check_failure = read_member(options, target_layout, "stack_check_failure");
				target.max_frame_size = read_number(options, target_layout, "max_frame_size");
			}
		}

		/*
		 * A package load_package checked on its own, as the root of a program of its own, by its folder. The
		 * program stays for the rest of the compilation, since its types are in what was written about it.
		 */
		struct LoadedProgram {
			ProgramInfo* program = nullptr;
			Options* options = nullptr;
		};

		std::mutex loaded_mutex;

		std::map<std::string, LoadedProgram>& loaded_programs() {
			// Never freed, like the programs
			static auto* loaded = new std::map<std::string, LoadedProgram>();
			return *loaded;
		}

		// Each folder compiler.subfolders listed, and what it found, in order, for a long-lived compiler (hemera --serve)
		std::mutex listings_mutex;
		std::vector<std::pair<std::string, std::vector<std::string>>>& listings() {
			static auto* kept = new std::vector<std::pair<std::string, std::vector<std::string>>>();
			return *kept;
		}

		// What compiler.declares was asked, and answered, in order, under listings_mutex
		std::vector<DeclarationAsked>& declarations_asked() {
			static auto* kept = new std::vector<DeclarationAsked>();
			return *kept;
		}

		// Whether a file's top level, or an #if chain's branches in it, declares name
		bool tree_declares(const ast::Node* node, std::string_view name) {
			for (const ast::Node* child : node->children) {
				if (ast::NodeType::DEFINITION == child->node_type && !child->children.empty()) {
					const ast::Node* names = child->children[0];
					if (ast::NodeType::IDENTIFIER == names->node_type) {
						if (names->value.value != nullptr && *names->value.value == name) {
							return true;
						}
					}
					else if (ast::NodeType::LIST == names->node_type) {
						for (const ast::Node* each : names->children) {
							if (ast::NodeType::IDENTIFIER == each->node_type && each->value.value != nullptr
								&& *each->value.value == name) {
								return true;
							}
						}
					}
				}
				else if (ast::NodeType::DIRECTIVE == child->node_type && child->value.value != nullptr
					&& (*child->value.value == "#if" || *child->value.value == "#else_if" || *child->value.value == "#else")
					&& tree_declares(child, name)) {
					return true;
				}
			}
			return false;
		}

		// A folder compile-time code gave: relative to the calling file's package, or absolute.
		std::filesystem::path folder_from(Call& call, std::string_view folder) {
			std::filesystem::path given(folder);
			return given.is_absolute() ? given : std::filesystem::path(call.file).parent_path() / given;
		}

		// The package in folder checked as a program of its own, the first time it's asked for.
		LoadedProgram load(Call& call, const std::string& folder) {
			std::scoped_lock<std::mutex> lock(loaded_mutex);
			auto iter = loaded_programs().find(folder);
			if (iter != loaded_programs().end()) {
				return iter->second;
			}
			LoadedProgram loaded;
			loaded.options = new Options();
			Options& options = *loaded.options;
			options.input = folder;
			options.output_name = "loaded";
			options.entry = "";
			options.startup_code = false;
			options.install_path = call.options->install_path;
			options.builtin_paths = call.options->builtin_paths;
			options.settings = call.options->settings;
			options.architecture = call.options->architecture;
			options.os = call.options->os;
			options.object_format = call.options->object_format;
			options.environment = call.options->environment;
			options.vendor = call.options->vendor;
			auto* context = new mlir::MLIRContext();
			context->loadDialect<mlir::BuiltinDialect>();
			context->loadDialect<mlir::func::FuncDialect>();
			context->loadDialect<::hmir::HemeraDialect>();
			auto* builder = new mlir::OpBuilder(context);
			auto* module = new mlir::ModuleOp(mlir::ModuleOp::create(builder->getUnknownLoc(), "loaded"));
			loaded.program = new ProgramInfo(context, builder, module);
			kick_off_processing(loaded.program, loaded.options);
			loaded_programs()[folder] = loaded;
			return loaded;
		}

		// The program a PackageInfo record at path is from, when it isn't the calling program: one load_package checked.
		bool program_of(const std::string& path, ProgramInfo*& program, const Options*& options) {
			std::scoped_lock<std::mutex> lock(loaded_mutex);
			auto iter = loaded_programs().find(path);
			if (iter == loaded_programs().end()) {
				return false;
			}
			program = iter->second.program;
			options = iter->second.options;
			return true;
		}

		const char* operating_system_name(OSType os) {
			return OSType::Win32 == os ? "Windows" : OSType::Linux == os ? "Linux" : OSType::Darwin == os || OSType::MacOSX == os ? "Mac"
				: OSType::UEFI == os ? "UEFI" : OSType::SlopOS == os ? "SlopOS" : "None";
		}

		// The options given on the command line, as BuildOptions.
		void write_build_options(Call& call, uint8_t* record, const TypeInfoStruct* layout, bool current) {
			CompileTimeData& data = call.data;
			const Options& options = *call.options;
			if (current) {
				data.write_text(record, layout, "name", std::filesystem::path(options.output_name).filename().string());
				data.write_text(record, layout, "root", options.input.string());
				data.write_text(record, layout, "entry", options.entry);
				data.write_number(record, layout, "test", options.test);
				data.write_text(record, layout, "test_filter", options.test_filter);
				data.write_text(record, layout, "test_tags", options.test_tags);
				data.write_number(record, layout, "test_seed", options.test_seed);
				data.write_number(record, layout, "test_seeded", options.test_seeded);
				data.write_number(record, layout, "test_runs", options.test_runs);
			}
			data.write_text(record, layout, "output_path", current ? options.output_name : "");
			// The warnings --allow and --deny gave, which a target made from these keeps
			auto joined = [](const std::vector<std::string>& patterns) {
				std::string text;
				for (const std::string& pattern : patterns) {
					text += text.empty() ? pattern : "," + pattern;
				}
				return text;
			};
			data.write_text(record, layout, "allowed_warnings", joined(options.allowed_warnings));
			data.write_text(record, layout, "denied_warnings", joined(options.denied_warnings));
			// Settings, as a dynamic array that uses the calling code's allocator, so it can be added to
			size_t offset = 0;
			const TypeInfo* field_type = nullptr;
			if (CompileTimeData::find_field(layout, "settings", offset, field_type) && !options.settings.empty()) {
				const TypeInfoStruct* setting = struct_of(static_cast<const TypeInfoArray*>(get_base_type(field_type))->element_type);
				uint8_t* elements = data.allocate(setting->size * options.settings.size(), setting->alignment);
				for (size_t i = 0; i < options.settings.size(); ++i) {
					data.write_text(elements + i * setting->size, setting, "name", options.settings[i].first);
					data.write_text(elements + i * setting->size, setting, "value", options.settings[i].second);
				}
				//TODO(claude) the context's allocator, so build code can grow it; until then it can't be added to
				uint8_t* settings = record + offset;
				CompileTimeData::write_number_at(settings, 8, options.settings.size());
				CompileTimeData::write_number_at(settings + 8, 8, reinterpret_cast<uintptr_t>(elements));
				CompileTimeData::write_number_at(settings + 16, 8, options.settings.size());
			}
			if (CompileTimeData::find_field(layout, "backend_options", offset, field_type)) {
				const TypeInfoStruct* backend = struct_of(field_type);
				uint8_t* at = record + offset;
				data.write_member(at, backend, "backend_type", "LLVM");
				const char* level = OptimizationLevel::O0 == options.optimization_level ? "O0" : OptimizationLevel::O1 == options.optimization_level ? "O1"
					: OptimizationLevel::O3 == options.optimization_level ? "O3" : "O2";
				data.write_member(at, backend, "optimization_level", level);
				data.write_number(at, backend, "debug_info", options.debug_info);
			}
			data.write_member(record, layout, "configuration", !options.configuration.empty() ? options.configuration
				: options.debug_info ? "Debug" : "Release");
			if (CompileTimeData::find_field(layout, "target_options", offset, field_type)) {
				const TypeInfoStruct* target = struct_of(field_type);
				uint8_t* at = record + offset;
				data.write_member(at, target, "architecture", ArchType::aarch64 == options.architecture ? "arm64" : ArchType::x86 == options.architecture ? "x86"
					: ArchType::arm == options.architecture ? "arm" : ArchType::riscv64 == options.architecture ? "riscv64" : "x86_64");
				data.write_member(at, target, "os", options.startup_code || OSType::UnknownOS != options.os ? operating_system_name(options.os) : "None");
				data.write_member(at, target, "output_type", "Executable");
				data.write_text(at, target, "cpu", options.cpu);
				data.write_text(at, target, "cpu_features", options.cpu_features);
				data.write_member(at, target, "code_model", TargetCodeModel::Kernel == options.code_model ? "Kernel" : TargetCodeModel::Small == options.code_model ? "Small"
					: TargetCodeModel::Medium == options.code_model ? "Medium" : "Default");
				data.write_member(at, target, "relocation_model", TargetRelocationModel::Static == options.relocation_model ? "Static" : "Default");
				data.write_number(at, target, "red_zone", options.red_zone);
				data.write_number(at, target, "address_zero_is_memory", options.address_zero_is_memory);
				data.write_number(at, target, "control_flow_integrity", options.control_flow_integrity);
				data.write_number(at, target, "coverage", options.coverage);
				data.write_number(at, target, "model_checked", options.model_checked);
				data.write_text(at, target, "linker_script", options.linker_script.empty() ? std::string() : options.linker_script.string());
				data.write_text(at, target, "linker", options.linker);
				data.write_number(at, target, "startup_code", options.startup_code);
				data.write_member(at, target, "stack_check_failure", TargetStackCheck::Trap == options.stack_check ? "Trap" : "Morestack");
				data.write_number(at, target, "max_frame_size", options.max_frame_size);
			}
		}

		// The type a type value is, from its descriptor's address.
		const TypeInfo* described(Call& call, const uint8_t* argument) {
			const auto& types = call.data.described_types();
			auto iter = types.find(static_cast<uintptr_t>(read_u64(argument)));
			return iter != types.end() ? iter->second : nullptr;
		}

		// What kind of type something is, for saying why a requirement isn't met.
		std::string kind_of(const TypeInfo* type) {
			const TypeInfo* base_type = get_base_type(type);
			if (base_type == nullptr) {
				return "nothing";
			}
			switch (base_type->variant) {
			case TypeInfoVariant::INTEGER: return static_cast<const TypeInfoInteger*>(base_type)->is_signed ? "a signed integer" : "an unsigned integer";
			case TypeInfoVariant::FLOAT: return "a float";
			case TypeInfoVariant::BOOLEAN: return "a boolean";
			case TypeInfoVariant::CHAR: return "a character";
			case TypeInfoVariant::ENUM: return "an enum";
			case TypeInfoVariant::POINTER: return "a pointer";
			case TypeInfoVariant::STRING: return "a string";
			case TypeInfoVariant::STRUCT: return "a struct";
			case TypeInfoVariant::UNION: return "a union";
			case TypeInfoVariant::ARRAY: return "an array";
			case TypeInfoVariant::FUNCTION: return "a function";
			case TypeInfoVariant::ANY: return "an any";
			case TypeInfoVariant::TYPE: return "a type";
			case TypeInfoVariant::COMPLEX: return "a complex number";
			case TypeInfoVariant::QUATERNION: return "a quaternion";
			case TypeInfoVariant::VECTOR: return "a vector";
			case TypeInfoVariant::MATRIX: return "a matrix";
			case TypeInfoVariant::VOID: return "void";
			case TypeInfoVariant::ALIAS: return "an alias";
			case TypeInfoVariant::ARCHETYPE: return "a generic's type parameter";
			}
			return "a type";
		}

		/*
		 * compiler.require_equality(T) and the rest, called by a #constraint function while it's checked:
		 * each adds why it isn't met to what the constraint found, and checking goes on. note adds detail
		 * to the last one.
		 */
		void carry_out_requirement(Call& call) {
			const std::string_view name = call.name;
			std::vector<std::string>* unsatisfied = service_scope != nullptr ? service_scope->unsatisfied : nullptr;
			if (unsatisfied == nullptr) {
				report_error(ErrorCode::E4029, call.file, 0, 0, std::format("compiler.{} is only for #constraint functions", name));
				return;
			}
			if (name == "note") {
				const std::string detail = format_compile_time(read_string(call.arguments[0]),
					reinterpret_cast<const void*>(read_u64(call.arguments[1] + 8)), read_u64(call.arguments[1]));
				if (!unsatisfied->empty()) {
					unsatisfied->back() += "; " + detail;
				}
				return;
			}
			// require_any: each alternative's failures, then all of them gone if one was met, or one reason
			if (name == "require_any_begin") {
				service_scope->alternatives.push_back({ unsatisfied->size() });
				return;
			}
			if (name == "require_any_next") {
				if (!service_scope->alternatives.empty()) {
					service_scope->alternatives.back().push_back(unsatisfied->size());
				}
				return;
			}
			if (name == "require_any_end") {
				if (service_scope->alternatives.empty()) {
					return;
				}
				const std::vector<size_t> ends = service_scope->alternatives.back();
				service_scope->alternatives.pop_back();
				bool met = false;
				std::string reasons;
				for (size_t i = 0; i + 1 < ends.size(); ++i) {
					if (ends[i] == ends[i + 1]) {
						met = true;
					}
					for (size_t j = ends[i]; j < ends[i + 1] && j < unsatisfied->size(); ++j) {
						reasons += (reasons.empty() ? "" : j == ends[i] ? ", or " : "; ") + (*unsatisfied)[j];
					}
				}
				unsatisfied->resize(std::min(ends.front(), unsatisfied->size()));
				if (!met) {
					unsatisfied->push_back(std::format("none of these holds: {}", reasons));
				}
				return;
			}
			if (name == "require") {
				if (*call.arguments[0] == 0) {
					unsatisfied->push_back(format_compile_time(read_string(call.arguments[1]),
						reinterpret_cast<const void*>(read_u64(call.arguments[2] + 8)), read_u64(call.arguments[2])));
				}
				return;
			}
			const TypeInfo* type = described(call, call.arguments[0]);
			const TypeInfo* base_type = get_base_type(type);
			const std::string type_name = type != nullptr ? to_string(type) : "the type";
			const TypeInfoVariant variant = base_type != nullptr ? base_type->variant : TypeInfoVariant::VOID;
			const bool integer = TypeInfoVariant::INTEGER == variant;
			const bool is_signed = integer && static_cast<const TypeInfoInteger*>(base_type)->is_signed;
			const bool floating = TypeInfoVariant::FLOAT == variant;
			auto require = [&](bool holds, std::string why) {
				if (!holds) {
					unsatisfied->push_back(std::move(why));
				}
			};
			const std::string kind = kind_of(type);
			if (name == "require_equality") {
				require(integer || floating || TypeInfoVariant::BOOLEAN == variant || TypeInfoVariant::CHAR == variant
					|| TypeInfoVariant::ENUM == variant || TypeInfoVariant::POINTER == variant || TypeInfoVariant::STRING == variant
					|| TypeInfoVariant::FUNCTION == variant || TypeInfoVariant::TYPE == variant,
					std::format("{} is {}, which has no ==", type_name, kind));
			}
			else if (name == "require_ordering") {
				require(integer || floating || TypeInfoVariant::CHAR == variant, std::format("{} is {}, which has no <", type_name, kind));
			}
			else if (name == "require_integer") {
				require(integer, std::format("{} is {}, not an integer", type_name, kind));
			}
			else if (name == "require_signed") {
				require(is_signed, std::format("{} is {}, not a signed integer", type_name, kind));
			}
			else if (name == "require_unsigned") {
				require(integer && !is_signed, std::format("{} is {}, not an unsigned integer", type_name, kind));
			}
			else if (name == "require_float") {
				require(floating, std::format("{} is {}, not a float", type_name, kind));
			}
			else if (name == "require_numeric") {
				require(integer || floating, std::format("{} is {}, not a number", type_name, kind));
			}
			else if (name == "require_field") {
				const std::string_view field = read_string(call.arguments[1]);
				const TypeInfo* wanted = described(call, call.arguments[2]);
				bool found = false;
				bool matches = false;
				std::string actual;
				if (TypeInfoVariant::STRUCT == variant) {
					for (const StructMember& member : static_cast<const TypeInfoStruct*>(base_type)->members) {
						if (member.name != nullptr && std::string_view(*member.name) == field) {
							found = true;
							matches = get_base_type_or_alias(member.member_type) == get_base_type_or_alias(wanted);
							actual = to_string(member.member_type);
						}
					}
				}
				else if (TypeInfoVariant::ARRAY == variant && field == "count") {
					found = true;
					matches = get_base_type_or_alias(wanted) == get_base_type_or_alias(BUILTIN_usize);
					actual = "usize";
				}
				if (!found) {
					unsatisfied->push_back(std::format("{} is {} without a field {}", type_name, kind, field));
				}
				else if (!matches) {
					unsatisfied->push_back(std::format("{}'s {} is {}, not {}", type_name, field, actual,
						wanted != nullptr ? to_string(wanted) : "that"));
				}
			}
			else if (name == "require_copyable") {
				require(!is_owned(type), std::format("{} is #owned, so it's moved and released, not copied", type_name));
			}
			else if (name == "require_mutable") {
				const bool given_mut = type != nullptr && TypeInfoVariant::ALIAS == type->variant
					&& static_cast<const TypeInfoAlias*>(type)->mutable_argument;
				require(given_mut, std::format("{} is given without mut, so what points to it can't change it", type_name));
			}
			else if (name == "require_view") {
				// An array, view or dynamic array of element: what for loops, indexing and count need
				const TypeInfo* wanted = described(call, call.arguments[1]);
				if (TypeInfoVariant::ARRAY != variant) {
					unsatisfied->push_back(std::format("{} is {}, not an array or view", type_name, kind));
				}
				else if (get_base_type_or_alias(static_cast<const TypeInfoArray*>(base_type)->element_type) != get_base_type_or_alias(wanted)) {
					unsatisfied->push_back(std::format("{} holds {}, not {}", type_name,
						to_string(static_cast<const TypeInfoArray*>(base_type)->element_type), wanted != nullptr ? to_string(wanted) : "that"));
				}
			}
			else {
				report_error(ErrorCode::E4024, call.file, 0, 0, std::format("compiler.{} isn't supported yet", name));
			}
		}

		// The tree a Code this run made holds, or null.
		const ast::Node* code_tree(uint64_t handle) {
			const auto& codes = service_scope->codes;
			return handle == 0 || handle > codes.size() ? nullptr : codes[handle - 1];
		}

		// base/compiler's Code, in the program compile-time code runs in.
		const TypeInfo* code_type(Call& call) {
			std::scoped_lock<std::mutex> lock(call.program->names.mutex);
			auto iter = call.program->names.declarations.find(std::make_pair(intern(std::format("{}compiler", BASE_PACKAGE_PREFIX)),
				intern(std::string("Code"))));
			return iter != call.program->names.declarations.end() ? iter->second->type_value : nullptr;
		}

		/*
		 * What an any holds, for #insert to splice (docs/compilation.md, Code Values): a Code, a type, or a
		 * number, boolean, character, string or enum member. False, having reported why, for anything else.
		 */
		bool read_spliced(Call& call, const uint8_t* any, Spliced& spliced) {
			const uint8_t* data = reinterpret_cast<const uint8_t*>(read_u64(any));
			const TypeInfo* type = described(call, any + 8);
			const TypeInfo* base_type = type != nullptr ? get_base_type(type) : nullptr;
			if (base_type == nullptr || data == nullptr) {
				report_error(ErrorCode::E4029, call.file, 0, 0, "#insert was given something without a type");
				service_scope->code_reported = true;
				return false;
			}
			const TypeInfo* code = code_type(call);
			if (code != nullptr && base_type == get_base_type(code)) {
				spliced.kind = Spliced::Kind::CODE;
				spliced.tree = code_tree(read_u64(data));
				return spliced.tree != nullptr;
			}
			const size_t size = base_type->size;
			uint64_t bits = 0;
			std::memcpy(&bits, data, std::min<size_t>(size, 8));
			if (TypeInfoVariant::TYPE == base_type->variant) {
				spliced.kind = Spliced::Kind::TYPE;
				spliced.type = described(call, data);
				return spliced.type != nullptr;
			}
			if (TypeInfoVariant::INTEGER == base_type->variant) {
				spliced.kind = Spliced::Kind::INTEGER;
				const bool is_signed = static_cast<const TypeInfoInteger*>(base_type)->is_signed;
				const unsigned shift = static_cast<unsigned>(64 - 8 * std::min<size_t>(size, 8));
				const int64_t signed_value = static_cast<int64_t>(bits << shift) >> shift;
				spliced.negative = is_signed && signed_value < 0;
				spliced.magnitude = spliced.negative ? 0 - static_cast<uint64_t>(signed_value) : bits;
				return true;
			}
			if (TypeInfoVariant::FLOAT == base_type->variant) {
				spliced.kind = Spliced::Kind::FLOAT;
				if (size == 4) {
					float value = 0;
					std::memcpy(&value, data, 4);
					spliced.floating = static_cast<double>(value);
				}
				else {
					std::memcpy(&spliced.floating, data, 8);
				}
				if (!std::isfinite(spliced.floating)) {
					report_error(ErrorCode::E4029, call.file, 0, 0, std::format("#insert can't make a literal of {}", spliced.floating));
					service_scope->code_reported = true;
					return false;
				}
				return true;
			}
			if (TypeInfoVariant::BOOLEAN == base_type->variant) {
				spliced.kind = Spliced::Kind::BOOLEAN;
				spliced.magnitude = bits & 0xff;
				return true;
			}
			if (TypeInfoVariant::CHAR == base_type->variant) {
				spliced.kind = Spliced::Kind::CHARACTER;
				spliced.magnitude = bits;
				return true;
			}
			if (TypeInfoVariant::STRING == base_type->variant) {
				spliced.kind = Spliced::Kind::STRING;
				spliced.text = std::string(read_string(data));
				return true;
			}
			if (TypeInfoVariant::ENUM == base_type->variant) {
				auto enumeration = static_cast<const TypeInfoEnum*>(base_type);
				for (size_t i = 0; i < enumeration->values.size() && i < enumeration->members.size(); ++i) {
					if (enumeration->values[i] == bits) {
						spliced.kind = Spliced::Kind::ENUM_MEMBER;
						spliced.type = type;
						spliced.text = std::string(*enumeration->members[i]);
						return true;
					}
				}
				report_error(ErrorCode::E4029, call.file, 0, 0, std::format("#insert was given {} {}, which isn't one of its members",
					to_string(type), bits));
				service_scope->code_reported = true;
				return false;
			}
			report_error(ErrorCode::E4029, call.file, 0, 0, std::format("#insert can't put {} into code", to_string(type)));
			service_scope->code_reported = true;
			return false;
		}

		// A new Code this run made, holding tree: its handle, 0 for none.
		uint64_t keep_code(const ast::Node* tree) {
			if (tree == nullptr) {
				return 0;
			}
			service_scope->codes.push_back(tree);
			return service_scope->codes.size();
		}

		// What a piece of code is, base/compiler's CodeKind, by its tree's root.
		uint64_t code_kind_of(const ast::Node* tree) {
			const std::string_view word = tree->value.value != nullptr ? std::string_view(*tree->value.value) : std::string_view();
			if (ast::NodeType::BLOCK == tree->node_type) {
				return 1;
			}
			if (ast::NodeType::IDENTIFIER == tree->node_type && tree->children.empty() && tree->type == nullptr) {
				return 2;
			}
			if (ast::NodeType::TYPE == tree->node_type) {
				return 3;
			}
			if (ast::NodeType::LITERAL == tree->node_type || (ast::NodeType::UNARY_OPERATOR == tree->node_type
				&& tree->children.size() == 1 && ast::NodeType::LITERAL == tree->children[0]->node_type)) {
				return 4;
			}
			if (is_code_list(tree)) {
				return 5;
			}
			if (ast::NodeType::STRUCT == tree->node_type && word == "fields") {
				return 6;
			}
			if (ast::NodeType::UNION == tree->node_type && word == "variants") {
				return 7;
			}
			if (ast::NodeType::ENUM == tree->node_type && word == "members") {
				return 8;
			}
			if (ast::NodeType::LIST == tree->node_type && word == "patterns") {
				return 9;
			}
			if (ast::NodeType::LIST == tree->node_type && word == "cases") {
				return 10;
			}
			return 0;
		}

		/*
		 * base/compiler's functions that make and look at code (docs/compilation.md, Code Values): whether name
		 * is one of them, having carried it out.
		 */
		bool carry_out_code(Call& call) {
			CompileTimeData& data = call.data;
			const std::string_view name = call.name;
			ProgramInfo* program = call.program;
			const bool makes = name == "name" || name == "literal" || name == "type_code" || name == "list" || name == "parameters"
				|| name == "arguments";
			std::string file;
			uint32_t line = 0;
			uint16_t column = 0;
			if (makes) {
				read_location(call, 1, file, line, column);
			}
			if (name == "name") {
				// Its parts, joined
				const uint8_t* parts = call.arguments[0];
				const uint8_t* strings = reinterpret_cast<const uint8_t*>(read_u64(parts + 8));
				std::string text;
				for (uint64_t i = 0; i < read_u64(parts); ++i) {
					text += read_string(strings + i * 16);
				}
				uint64_t handle = 0;
				if (!lexer::is_identifier(text)) {
					report_error(ErrorCode::E4029, file, line, column, std::format("compiler.name needs a name, not \"{}\"", text));
					service_scope->code_reported = true;
				}
				else {
					handle = keep_code(make_name(program->made_nodes, text, file, line));
				}
				CompileTimeData::write_number_at(call.result, 8, handle);
				return true;
			}
			if (name == "literal") {
				Spliced value;
				uint64_t handle = 0;
				if (read_spliced(call, call.arguments[0], value)) {
					if (Spliced::Kind::CODE == value.kind || Spliced::Kind::TYPE == value.kind) {
						report_error(ErrorCode::E4029, file, line, column,
							"compiler.literal takes a number, boolean, character, string or enum member");
						service_scope->code_reported = true;
					}
					else {
						handle = keep_code(make_value(program->made_nodes, program->quotes, value, file, line));
					}
				}
				CompileTimeData::write_number_at(call.result, 8, handle);
				return true;
			}
			if (name == "type_code") {
				Spliced value;
				value.kind = Spliced::Kind::TYPE;
				value.type = described(call, call.arguments[0]);
				const uint64_t handle = value.type != nullptr ? keep_code(make_value(program->made_nodes, program->quotes, value, file, line)) : 0;
				CompileTimeData::write_number_at(call.result, 8, handle);
				return true;
			}
			if (name == "list") {
				const uint8_t* items = call.arguments[0];
				const uint64_t count = read_u64(items);
				const uint8_t* handles = reinterpret_cast<const uint8_t*>(read_u64(items + 8));
				std::vector<const ast::Node*> trees;
				for (uint64_t i = 0; i < count; ++i) {
					const ast::Node* tree = code_tree(read_u64(handles + i * 8));
					if (tree != nullptr) {
						trees.push_back(tree);
					}
				}
				CompileTimeData::write_number_at(call.result, 8, keep_code(make_list(program->made_nodes, trees, file, line)));
				return true;
			}
			// A type value is the address of its description, at compile time as in the program
			if (name == "described_type") {
				CompileTimeData::write_number_at(call.result, 8, read_u64(call.arguments[0]));
				return true;
			}
			if (name == "parameters" || name == "arguments") {
				const TypeInfo* type = described(call, call.arguments[0]);
				const TypeInfo* function = type != nullptr ? get_base_type(type) : nullptr;
				uint64_t handle = 0;
				if (function == nullptr || TypeInfoVariant::FUNCTION != function->variant) {
					report_error(ErrorCode::E4029, file, line, column, std::format("compiler.{} takes a function type, not {}", name,
						type != nullptr ? to_string(type) : "nothing"));
					service_scope->code_reported = true;
				}
				else {
					handle = keep_code(make_parameters(program->made_nodes, static_cast<TypeInfoFunction const*>(function),
						name == "arguments", file, line));
				}
				CompileTimeData::write_number_at(call.result, 8, handle);
				return true;
			}
			if (name == "code_kind" || name == "identifier_of" || name == "items_of" || name == "location_of") {
				const ast::Node* tree = code_tree(read_u64(call.arguments[0]));
				if (name == "code_kind") {
					CompileTimeData::write_number_at(call.result, call.type->output[0].type->size, tree != nullptr ? code_kind_of(tree) : 0);
				}
				else if (name == "identifier_of") {
					const bool named = tree != nullptr && code_kind_of(tree) == 2 && tree->value.value != nullptr;
					write_optional(call, named, [&](uint8_t* at, const TypeInfoStruct*) {
						data.write_text_at(at, std::string_view(*tree->value.value));
					});
				}
				else if (name == "items_of") {
					const uint64_t kind = tree != nullptr ? code_kind_of(tree) : 0;
					const bool has_items = kind == 1 || kind >= 5;
					const size_t count = has_items ? tree->children.size() : 0;
					auto handles = reinterpret_cast<uint64_t*>(data.allocate(8 * std::max<size_t>(count, 1), 8));
					for (size_t i = 0; i < count; ++i) {
						handles[i] = keep_code(tree->children[i]);
					}
					CompileTimeData::write_view_at(call.result, count > 0 ? handles : nullptr, count);
				}
				else {
					const std::shared_ptr<const ast::Origin> origin = tree != nullptr ? program->made_nodes.origin(tree) : nullptr;
					write_location(data, call.result, call.type->output[0].type, origin != nullptr ? origin->file : std::string_view(),
						tree != nullptr ? tree->value.line_number : 0, tree != nullptr ? tree->value.column_number : 0);
				}
				return true;
			}
			return false;
		}

		void carry_out(Call& call) {
			CompileTimeData& data = call.data;
			const std::string_view name = call.name;
			// #code's copy of its quote, with what its #inserts splice (docs/compilation.md, Code Values)
			if (name == "quote_code") {
				const auto quote = reinterpret_cast<const ast::Node*>(read_u64(call.arguments[0]));
				const uint8_t* splices = call.arguments[1];
				const uint64_t count = read_u64(splices);
				const uint8_t* items = reinterpret_cast<const uint8_t*>(read_u64(splices + 8));
				std::vector<Spliced> spliced(count);
				for (uint64_t i = 0; i < count; ++i) {
					if (!read_spliced(call, items + i * 16, spliced[i])) {
						return;
					}
				}
				const ast::Node* made = make_code(call.program->made_nodes, call.program->quotes, quote, spliced);
				uint64_t handle = 0;
				if (made != nullptr) {
					service_scope->codes.push_back(made);
					handle = service_scope->codes.size();
				}
				CompileTimeData::write_number_at(call.result, 8, handle);
				return;
			}
			if (name == "code_text") {
				data.write_text_at(call.result, code_source(code_tree(read_u64(call.arguments[0])), call.program->quotes));
				return;
			}
			if (carry_out_code(call)) {
				return;
			}
			if (name == "report_error" || name == "report_warning") {
				std::string file;
				uint32_t line = 0;
				uint16_t column = 0;
				read_location(call, 0, file, line, column);
				// Reported with the path on disk, as the compiler's own diagnostics are
				file = path_on_disk(file);
				const std::string message = format_compile_time(read_string(call.arguments[1]),
					reinterpret_cast<const void*>(read_u64(call.arguments[2] + 8)), read_u64(call.arguments[2]));
				// Held until the run is known to count: one that described a function too early is run again
				if (service_scope != nullptr) {
					service_scope->reports.push_back({ name == "report_error", file, line, column, message });
				}
				else if (name == "report_error") {
					report_error(ErrorCode::E4029, file, line, column, message);
				}
				else {
					report_warning(WarningCode::W4001, file, line, column, message);
				}
				return;
			}
			if (name == "report") {
				// compiler.report(kind, prefix, code, location, format_string, params...): a diagnostic with a code of its own
				const bool error = read_unsigned(call.arguments[0], call.type->input[0].type->size) == 1;
				const std::string prefix(read_string(call.arguments[1]));
				const std::string code(read_string(call.arguments[2]));
				std::string file;
				uint32_t line = 0;
				uint16_t column = 0;
				read_location(call, 3, file, line, column);
				// Reported with the path on disk, as the compiler's own diagnostics are
				file = path_on_disk(file);
				const std::string message = format_compile_time(read_string(call.arguments[4]),
					reinterpret_cast<const void*>(read_u64(call.arguments[5] + 8)), read_u64(call.arguments[5]));
				const char letter = error ? 'E' : 'W';
				std::string wrong;
				if (!lexer::is_identifier(prefix)) {
					wrong = std::format("the prefix \"{}\" isn't a name, as a package's is", prefix);
				}
				else if (prefix == COMPILER_PREFIX) {
					wrong = std::format("the prefix {} is the compiler's own", COMPILER_PREFIX);
				}
				else if (code.size() < 2 || code[0] != letter || !std::all_of(code.begin(), code.end(),
					[](char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9'); })) {
					wrong = std::format("the code \"{}\" isn't {} and ASCII letters and digits after it, as {} {} is", code,
						letter, error ? "an" : "a", error ? "error" : "warning");
				}
				if (!wrong.empty()) {
					report_error(ErrorCode::E4029, file, line, column, std::format("compiler.report: {}", wrong));
				}
				else if (service_scope != nullptr) {
					// Held until the run is known to count, as report_error's and report_warning's are
					service_scope->reports.push_back({ error, file, line, column, message, prefix, code });
				}
				else {
					report_coded(error, prefix, code, file, line, column, message);
				}
				return;
			}
			if (name == "note_file") {
				// compiler.note_file(path, use): a file compile-time code used, for the build cache (build_cache.h)
				const std::string path(read_string(call.arguments[0]));
				const uint64_t use = read_unsigned(call.arguments[1], call.type->input[1].type->size);
				note_file_use(path, use <= static_cast<uint64_t>(FileUse::UNTRACKED) ? static_cast<FileUse>(use) : FileUse::UNTRACKED);
				return;
			}
			if (name == "checking") {
				// compiler.checking(): whether the build only checks (--check), so compile-time code writes nothing
				CompileTimeData::write_number_at(call.result, call.type->output[0].type->size,
					BuildExtent::CHECK == call.options->build_extent ? 1 : 0);
				return;
			}
			if (name == "build_permissions") {
				const TypeInfoStruct* layout = struct_of(call.type->output[0].type);
				const bool granted = call.options->allow_run && call.build_started;
				data.write_number(call.result, layout, "run_processes", granted);
				data.write_number(call.result, layout, "write_outside_output", granted);
				return;
			}
			// A constraint's requirements (docs/types.md, Constraints): what isn't satisfied, and why
			if (name.starts_with("require") || name == "note") {
				carry_out_requirement(call);
				return;
			}
			if (name == "target_setting") {
				const std::string_view setting = read_string(call.arguments[0]);
				std::string_view value = read_string(call.arguments[1]);
				for (const auto& [setting_name, setting_value] : call.options->settings) {
					if (setting_name == setting) {
						value = setting_value;
					}
				}
				data.write_text_at(call.result, value);
				return;
			}
			if (name == "command_line_options" || name == "current_build_options") {
				write_build_options(call, call.result, struct_of(call.type->output[0].type), name == "current_build_options");
				return;
			}
			if (name == "package_info") {
				hemera::PackageInfo* package = imported(call, read_string(call.arguments[0]));
				write_optional(call, package != nullptr, [&](uint8_t* at, const TypeInfoStruct* layout) {
					write_package(call, at, layout, package, call.program->names_package_constants);
				});
				return;
			}
			if (name == "subfolders") {
				std::error_code error;
				const std::filesystem::path folder = std::filesystem::canonical(folder_from(call, read_string(call.arguments[0])), error);
				std::vector<std::string> found;
				if (!error) {
					for (const std::filesystem::directory_entry& entry : std::filesystem::directory_iterator(folder, error)) {
						if (entry.is_directory()) {
							found.push_back(std::filesystem::canonical(entry.path(), error).string());
						}
					}
				}
				std::sort(found.begin(), found.end());
				{
					std::scoped_lock<std::mutex> lock(listings_mutex);
					listings().emplace_back(folder.string(), found);
				}
				uint8_t* names = data.allocate(16 * std::max<size_t>(found.size(), 1), 8);
				for (size_t i = 0; i < found.size(); ++i) {
					data.write_text_at(names + i * 16, found[i]);
				}
				CompileTimeData::write_view_at(call.result, found.empty() ? nullptr : names, found.size());
				return;
			}
			if (name == "declares") {
				std::error_code error;
				const std::filesystem::path folder = std::filesystem::canonical(folder_from(call, read_string(call.arguments[0])), error);
				const std::string wanted(read_string(call.arguments[1]));
				const bool found = !error && package_declares(folder.string(), wanted, *call.options);
				{
					std::scoped_lock<std::mutex> lock(listings_mutex);
					declarations_asked().push_back(DeclarationAsked{ error ? std::string() : folder.string(), wanted, found });
				}
				CompileTimeData::write_number_at(call.result, call.type->output[0].type->size, found ? 1 : 0);
				return;
			}
			if (name == "load_package") {
				std::error_code error;
				const std::filesystem::path folder = std::filesystem::canonical(folder_from(call, read_string(call.arguments[0])), error);
				hemera::PackageInfo* package = nullptr;
				Call described = call;
				if (!error && std::filesystem::is_directory(folder)) {
					package = package_at(call.program, folder.string());
					if (package == nullptr) {
						const LoadedProgram loaded = load(call, folder.string());
						described.program = loaded.program;
						described.options = loaded.options;
						package = package_at(loaded.program, folder.string());
					}
				}
				write_optional(call, package != nullptr && package->files.size() > 0, [&](uint8_t* at, const TypeInfoStruct* layout) {
					// Whether the values are wanted is the reading program's to say, the one load_package was called in
					write_package(described, at, layout, package, call.program->names_package_constants);
				});
				return;
			}
			if (name == "find_constant" || name == "find_function") {
				const uint8_t* package = reinterpret_cast<const uint8_t*>(read_u64(call.arguments[0]));
				// In the program the record describes: one load_package checked, or during a check the target's
				const std::string path(package_path_of(call, package));
				const Options* loaded_options = nullptr;
				if (!program_of(path, call.program, loaded_options) && service_scope->reflected != nullptr) {
					call.program = service_scope->reflected;
					call.options = service_scope->reflected_options;
				}
				else if (loaded_options != nullptr) {
					call.options = loaded_options;
				}
				Declaration* found = declared(call, package_path_of(call, package), read_string(call.arguments[1]));
				const bool wanted = found != nullptr && (name == "find_constant" ? is_constant(found) : DeclarationKind::FUNCTION == found->kind);
				write_optional(call, wanted, [&](uint8_t* at, const TypeInfoStruct* layout) {
					if (name == "find_function") {
						write_function(call, at, layout, found);
						return;
					}
					const auto values = constant_values(call, alike_constants(call, found));
					write_constant(call, at, layout, found, values[0].first, values[0].second);
				});
				return;
			}
			if (name == "add_target") {
				BuildTarget target;
				read_build_options(call.arguments[0], struct_of(call.type->input[0].type), target);
				read_location(call, 1, target.location.file, target.location.line, target.location.column);
				BuildRegistry& registry = build_registry();
				std::scoped_lock<std::mutex> lock(registry.mutex);
				target.node = registry.next_node++;
				CompileTimeData::write_number_at(call.result, call.type->output[0].type->size, target.node);
				registry.targets.push_back(std::move(target));
				return;
			}
			if (name == "all_targets") {
				BuildRegistry& registry = build_registry();
				std::scoped_lock<std::mutex> lock(registry.mutex);
				auto nodes = reinterpret_cast<uint32_t*>(data.allocate(4 * std::max<size_t>(registry.targets.size(), 1), 4));
				for (size_t i = 0; i < registry.targets.size(); ++i) {
					nodes[i] = registry.targets[i].node;
				}
				CompileTimeData::write_view_at(call.result, nodes, registry.targets.size());
				return;
			}
			if (name == "add_check" || name == "add_step") {
				BuildCallback callback;
				callback.function = reinterpret_cast<const void*>(read_u64(call.arguments[0]));
				callback.caller = reinterpret_cast<void (*)(void*)>(call.arguments[call.count]);
				const size_t location_index = name == "add_check" ? 1 : 2;
				read_location(call, location_index, callback.location.file, callback.location.line, callback.location.column);
				// A step or check runs with the permissions of the run that registered it
				callback.build_started = call.build_started;
				// The code they're in has to stay loaded for the compiler to call them
				keep_running_code_loaded();
				BuildRegistry& registry = build_registry();
				std::scoped_lock<std::mutex> lock(registry.mutex);
				if (name == "add_check") {
					registry.checks.push_back(std::move(callback));
					return;
				}
				const uint8_t* after = call.arguments[1];
				auto nodes = reinterpret_cast<const uint32_t*>(read_u64(after + 8));
				for (size_t i = 0; i < read_u64(after); ++i) {
					callback.after.push_back(nodes[i]);
				}
				callback.node = registry.next_node++;
				CompileTimeData::write_number_at(call.result, call.type->output[0].type->size, callback.node);
				registry.steps.push_back(std::move(callback));
				return;
			}
			report_error(ErrorCode::E4024, call.file, 0, 0, std::format("compiler.{} isn't supported yet", name));
		}
	}

	static void compiler_service(const char* name, int64_t name_count, uint8_t* result, uint8_t* const* arguments,
		int64_t count, const uint8_t* context, const char* file, int64_t file_count) {

		ServiceScope* scope = service_scope;
		const std::string_view called(name, static_cast<size_t>(name_count));
		Declaration* declaration = nullptr;
		{
			std::scoped_lock<std::mutex> lock(scope->program->names.mutex);
			auto iter = scope->program->names.declarations.find(std::make_pair(intern(std::format("{}compiler", BASE_PACKAGE_PREFIX)),
				intern(std::string(called))));
			declaration = iter != scope->program->names.declarations.end() ? iter->second : nullptr;
		}
		// require_any's brackets aren't declared, since only the generator calls them (docs/types.md, Constraints)
		const bool bracket = called.starts_with("require_any_");
		if (!bracket && (declaration == nullptr || declaration->value_type == nullptr)) {
			return;
		}
		Call call{ called, result, arguments, static_cast<size_t>(count), context, std::string(file, static_cast<size_t>(file_count)),
			declaration != nullptr ? static_cast<TypeInfoFunction const*>(declaration->value_type) : nullptr, scope->program, scope->options,
			compile_time_data(scope->program) };
		call.build_started = scope->build_started;
		carry_out(call);
	}

	BuildRegistry& build_registry() {
		// Never freed: the build lasts until the compiler exits
		static auto* registry = new BuildRegistry();
		return *registry;
	}

	void reset_build_registry() {
		BuildRegistry& registry = build_registry();
		std::scoped_lock<std::mutex> lock(registry.mutex);
		registry.targets.clear();
		registry.checks.clear();
		registry.steps.clear();
		registry.next_node = 1;
	}

	// A path the build package gave, relative to its folder.
	static std::filesystem::path from_build(const Options& build, const std::string& path) {
		std::filesystem::path given(path);
		return given.is_absolute() ? given : build.input / given;
	}

	// Where a target's output goes: its output_path, or its name (or its root's folder's) in the current folder.
	static std::string target_output_name(const Options& build, const BuildTarget& target, const std::filesystem::path& root) {
		return !target.output_path.empty() ? from_build(build, target.output_path).string()
			: (std::filesystem::current_path() / (target.name.empty() ? root.filename().string() : target.name)).string();
	}

	bool target_options(const BuildTarget& target, const Options& build, Options& result) {
		auto refuse = [&](const std::string& why) {
			report_error(ErrorCode::E4029, target.location.file, target.location.line, target.location.column,
				std::format("target {}: {}", target.name, why));
			return false;
		};
		std::error_code error;
		const std::filesystem::path root = std::filesystem::canonical(from_build(build, target.root), error);
		if (target.root.empty() || error) {
			return refuse(std::format("its root package {} isn't a folder", target.root));
		}
		result.input = root;
		result.output_name = target_output_name(build, target, root);
		// Its folder made, for a build that writes it, as a build package's outputs needn't go where something is
		if (BuildExtent::CHECK != build.build_extent) {
			const std::filesystem::path folder = std::filesystem::path(result.output_name).parent_path();
			if (!folder.empty()) {
				std::filesystem::create_directories(folder, error);
				if (error) {
					return refuse(std::format("its output's folder {} couldn't be made: {}", folder.string(),
						error.message()));
				}
			}
		}
		result.entry = target.entry.empty() ? "main" : target.entry;
		if (target.test) {
			result.test = true;
			result.entry = std::string(TEST_ENTRY);
			result.test_filter = target.test_filter;
			result.test_tags = target.test_tags;
			result.test_seed = target.test_seed;
			result.test_seeded = target.test_seeded;
			result.test_runs = target.test_runs;
		}
		result.install_path = build.install_path;
		result.builtin_paths = build.builtin_paths;
		for (const auto& [location, path] : target.package_paths) {
			const BuiltinPackage package = location == "base" ? BuiltinPackage::BASE : location == "std" ? BuiltinPackage::STD
				: location == "user" ? BuiltinPackage::USER : BuiltinPackage::VENDOR;
			result.builtin_paths[package] = from_build(build, path);
		}
		result.settings = target.settings;
		result.overlays = build.overlays;
		result.allowed_warnings.clear();
		result.denied_warnings.clear();
		if (!add_warning_patterns(target.allowed_warnings, result.allowed_warnings)
			|| !add_warning_patterns(target.denied_warnings, result.denied_warnings)) {
			report_error(ErrorCode::E4046, target.location.file, target.location.line, target.location.column,
				std::format("target {}: a warning is written prefix:code, like hemera:W2001, prefix:* or *, not \"{}\" or \"{}\"",
					target.name, target.allowed_warnings, target.denied_warnings));
			return false;
		}
		result.build_extent = build.build_extent;
		result.time_phases = build.time_phases;
		result.use_cache = build.use_cache;
		result.cache_folder = build.cache_folder;
		result.check_documentation = build.check_documentation;
		result.optimization_level = target.optimization_level == "O0" ? OptimizationLevel::O0 : target.optimization_level == "O1" ? OptimizationLevel::O1
			: target.optimization_level == "O3" ? OptimizationLevel::O3 : OptimizationLevel::O2;
		result.debug_info = target.debug_info;
		// What the target's code is told it's built for, which needn't follow its debug info
		result.configuration = target.configuration;
		if (target.architecture == "x86_64") {
			result.architecture = ArchType::x86_64;
		}
		else if (target.architecture == "arm64") {
			result.architecture = ArchType::aarch64;
		}
		else if (target.architecture == "riscv64") {
			result.architecture = ArchType::riscv64;
		}
		else {
			return refuse(std::format("it's for {}, which can't be built yet", target.architecture));
		}
		if (target.os == "Windows") {
			result.os = OSType::Win32;
		}
		else if (target.os == "Linux" || target.os == "None" || target.os == "UEFI" || target.os == "SlopOS") {
			result.os = target.os == "Linux" ? OSType::Linux : target.os == "UEFI" ? OSType::UEFI
				: target.os == "SlopOS" ? OSType::SlopOS : OSType::UnknownOS;
			// A RISC-V UEFI application is linked as an ELF, then made into its image (docs/compilation.md, Linking)
			result.object_format = target.os == "UEFI" && ArchType::riscv64 != result.architecture ? ObjectFormatType::COFF
				: ObjectFormatType::ELF;
			result.environment = EnvironmentType::UnknownEnvironment;
			result.vendor = VendorType::UnknownVendor;
		}
		else if (target.os == "Mac" && ArchType::riscv64 != result.architecture) {
			result.os = OSType::MacOSX;
			result.object_format = ObjectFormatType::MachO;
			result.environment = EnvironmentType::UnknownEnvironment;
			result.vendor = VendorType::Apple;
		}
		else {
			return refuse(std::format("it's for {} on {}, which can't be built yet", target.os, target.architecture));
		}
		// Where a target's system libraries are linked from, as the command line gives it
		result.sysroot = build.sysroot;
		result.cpu = target.cpu.empty() ? "generic" : target.cpu;
		result.cpu_features = target.cpu_features;
		result.code_model = target.code_model == "Kernel" ? TargetCodeModel::Kernel : target.code_model == "Small" ? TargetCodeModel::Small
			: target.code_model == "Medium" ? TargetCodeModel::Medium : TargetCodeModel::Default;
		result.relocation_model = target.relocation_model == "Static" ? TargetRelocationModel::Static : TargetRelocationModel::PositionIndependent;
		result.red_zone = target.red_zone;
		result.address_zero_is_memory = target.address_zero_is_memory;
		result.control_flow_integrity = target.control_flow_integrity;
		result.coverage = target.coverage;
		result.model_checked = target.model_checked;
		result.startup_code = target.startup_code;
		// A typed library (docs/compilation.md, Typed Libraries): no startup code, and code that works wherever it's loaded
		if (target.output_type == "DynamicLibrary") {
			result.typed_library = true;
			result.startup_code = false;
			result.relocation_model = TargetRelocationModel::PositionIndependent;
		}
		result.output_name = output_stem(result.output_name, result.os, result.typed_library);
		const char* library_extension = OSType::Win32 == result.os ? ".dll" : "";
		for (const BuildLibrary& library : target.libraries) {
			if (!library.target.empty()) {
				// Another target of the build: its root, and its output's file, which goes beside the program
				const BuildTarget* found = nullptr;
				for (const BuildTarget& each : build_registry().targets) {
					if (each.name == library.target) {
						found = &each;
					}
				}
				std::error_code missing;
				const std::filesystem::path library_root = found != nullptr ? std::filesystem::canonical(from_build(build, found->root), missing)
					: std::filesystem::path();
				if (found == nullptr || found->output_type != "DynamicLibrary" || missing) {
					return refuse(std::format("it calls the library {}, which isn't a DynamicLibrary target of the build", library.target));
				}
				const std::string output = output_stem(target_output_name(build, *found, library_root), result.os, true);
				result.libraries.push_back({ library_root, std::filesystem::path(output).filename().string() + library_extension });
				continue;
			}
			std::error_code missing;
			const std::filesystem::path library_root = std::filesystem::canonical(from_build(build, library.root), missing);
			if (library.root.empty() || missing || library.file.empty()) {
				return refuse(std::format("the library at {} needs its package's folder and its file", library.root));
			}
			result.libraries.push_back({ library_root, library.file });
		}
		// Morestack where it's made: x86-64, AArch64 and RISC-V targets; off elsewhere, for now
		const bool grows = ArchType::x86_64 == result.architecture || ArchType::aarch64 == result.architecture
			|| ArchType::riscv64 == result.architecture;
		result.stack_check = target.stack_check_failure == "Trap" ? TargetStackCheck::Trap
			: target.stack_check_failure == "Morestack" && grows ? TargetStackCheck::Morestack : TargetStackCheck::Off;
		if (!target.linker_script.empty()) {
			result.linker_script = std::filesystem::canonical(from_build(build, target.linker_script), error);
			if (error) {
				return refuse(std::format("its linker script {} isn't there", target.linker_script));
			}
		}
		// The target's own library folders, then the command line's, which carry over like its settings
		for (const std::string& path : target.library_paths) {
			const std::filesystem::path folder = std::filesystem::canonical(from_build(build, path), error);
			if (error || !std::filesystem::is_directory(folder)) {
				return refuse(std::format("its library path {} isn't a folder", path));
			}
			result.library_paths.push_back(folder);
		}
		result.library_paths.insert(result.library_paths.end(), build.library_paths.begin(), build.library_paths.end());
		// A linker named by its path is relative to the build package's folder; one named alone is found on the PATH
		if (target.linker.find_first_of("/\\") != std::string::npos) {
			const std::filesystem::path linker = std::filesystem::canonical(from_build(build, target.linker), error);
			if (error || !std::filesystem::is_regular_file(linker)) {
				return refuse(std::format("its linker {} isn't there", target.linker));
			}
			result.linker = linker.string();
		}
		else {
			result.linker = target.linker;
		}
		result.max_frame_size = target.max_frame_size;
		return true;
	}

	/*
	 * A call into the build package's code: the frame its caller reads, with the services set up for the build
	 * program. Returns the function's boolean result, or false if it failed.
	 */
	static bool call_back(ProgramInfo* build, const Options& build_options, const BuildCallback& callback,
		std::vector<uint64_t>& frame, size_t result_offset, ProgramInfo* reflected = nullptr, const Options* reflected_options = nullptr) {

		CompileTimeData& data = compile_time_data(build);
		CompileTimeRun run;
		run.types = &data.described_types();
		run.file_path = callback.location.file;
		run.line = callback.location.line;
		run.column = callback.location.column;
		frame[0] = reinterpret_cast<uintptr_t>(callback.function);
		ServiceScope scope{ build, &build_options, reflected, reflected_options };
		scope.build_started = callback.build_started;
		ServiceScope* outer = service_scope;
		service_scope = &scope;
		const RunResult ran = call_loaded(callback.caller, frame.data(), run);
		service_scope = outer;
		// Called once the target's checked, so nothing it describes is waited for: what it reported counts
		report_held(scope);
		return RunResult::RAN == ran && reinterpret_cast<const uint8_t*>(frame.data())[result_offset] != 0;
	}

	bool run_build_checks(ProgramInfo* build, const Options& build_options, ProgramInfo* target, const Options& options,
		std::mutex& build_memory, double* waited) {

		BuildRegistry& registry = build_registry();
		if (registry.checks.empty()) {
			return true;
		}
		CompileTimeData& data = compile_time_data(build);
		const TypeInfoStruct* build_layout = data.compiler_struct("BuildOptions");
		const TypeInfoStruct* program_layout = data.compiler_struct("ProgramInfo");
		const TypeInfoStruct* package_layout = data.compiler_struct("PackageInfo");
		if (build_layout == nullptr || program_layout == nullptr || package_layout == nullptr) {
			return true;
		}
		/*
		 * The target as a check sees it: its options, and every package in its program, written in the build's
		 * memory with the build's layouts, about the target's declarations and types. Written beside other targets':
		 * the build's memory takes allocations and type descriptors from several threads, and only a value worked out
		 * here is copied in under the lock (worked_out), as the checks run under it
		 */
		Call call{ "", nullptr, nullptr, 0, nullptr, std::string(), nullptr, target, &options, data };
		call.build_memory = &build_memory;
		auto describing = std::make_unique<PhaseTimer>(options.time_phases, "describe the program for the build's checks");
		uint8_t* target_record = data.new_records(build_layout);
		write_build_options(call, target_record, build_layout, true);
		std::vector<hemera::PackageInfo*> packages;
		for (const auto& [path, package] : target->packages) {
			packages.push_back(package);
		}
		// By path, since the map's order is the paths' addresses
		std::sort(packages.begin(), packages.end(), [](const hemera::PackageInfo* a, const hemera::PackageInfo* b) {
			return std::string_view(*a->full_path) < std::string_view(*b->full_path);
		});
		/*
		 * Every package's constants worked out in one run, only when the build's code names PackageInfo.constants:
		 * otherwise nothing a check runs can read their values, and find_constant works out one on demand
		 */
		const bool with_values = build->names_package_constants;
		std::vector<Declaration*> constants;
		std::vector<std::pair<const TypeInfo*, const uint8_t*>> values;
		if (with_values) {
			for (hemera::PackageInfo* package : packages) {
				const std::vector<Declaration*> found = constants_of(target, text_of(package->full_path));
				constants.insert(constants.end(), found.begin(), found.end());
			}
			// Worked out in the target's own program, beside other targets': this is most of describing a target, when it's done
			values = constant_values(call, constants);
		}
		// And their functions' constant defaults
		std::vector<Declaration*> functions;
		for (hemera::PackageInfo* package : packages) {
			for (Declaration* declaration : declarations_of(target, text_of(package->full_path))) {
				if (DeclarationKind::FUNCTION == declaration->kind) {
					functions.push_back(declaration);
				}
			}
		}
		work_out_defaults(call, functions);
		KnownConstants known;
		for (size_t i = 0; i < constants.size(); ++i) {
			known[constants[i]] = values[i];
		}
		uint8_t* package_records = data.new_records(package_layout, packages.size());
		uint8_t* root = nullptr;
		for (size_t i = 0; i < packages.size(); ++i) {
			uint8_t* record = package_records + i * package_layout->size;
			write_package(call, record, package_layout, packages[i], with_values, &known);
			if (text_of(packages[i]->full_path) == options.input.string()) {
				root = record;
			}
		}
		uint8_t* program_record = data.new_records(program_layout);
		data.write_pointer(program_record, program_layout, "root", root);
		data.write_view(program_record, program_layout, "packages", package_records, packages.size());
		describing.reset();
		call.build_memory = nullptr;
		// The checks take turns, as they run the build's own code in its memory
		const auto asked = std::chrono::steady_clock::now();
		std::scoped_lock<std::mutex> holding(build_memory);
		if (waited != nullptr) {
			*waited += std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - asked).count();
		}
		bool passed = true;
		for (const BuildCallback& check : registry.checks) {
			PhaseTimer timer(options.time_phases, "a build check");
			std::vector<uint64_t> frame{ 0, reinterpret_cast<uintptr_t>(target_record), reinterpret_cast<uintptr_t>(program_record), 0 };
			passed = call_back(build, build_options, check, frame, 24, target, &options) && passed;
		}
		return passed;
	}

	bool run_build_steps(ProgramInfo* build, const Options& build_options) {
		BuildRegistry& registry = build_registry();
		CompileTimeData& data = compile_time_data(build);
		const TypeInfoStruct* output_layout = data.compiler_struct("TargetOutput");
		std::set<uint32_t> finished;
		for (const BuildTarget& target : registry.targets) {
			if (target.built) {
				finished.insert(target.node);
			}
		}
		bool passed = true;
		for (const BuildCallback& step : registry.steps) {
			// Each target it runs after, as a TargetOutput; it doesn't run if one of them didn't finish
			std::vector<const BuildTarget*> inputs;
			bool ready = output_layout != nullptr;
			for (uint32_t node : step.after) {
				if (!finished.contains(node)) {
					ready = false;
				}
				for (const BuildTarget& target : registry.targets) {
					if (target.node == node) {
						inputs.push_back(&target);
					}
				}
			}
			if (!ready) {
				report_error(ErrorCode::E4029, step.location.file, step.location.line, step.location.column,
					"this step didn't run, since something it runs after failed");
				passed = false;
				continue;
			}
			uint8_t* outputs = data.new_records(output_layout, inputs.size());
			for (size_t i = 0; i < inputs.size(); ++i) {
				uint8_t* record = outputs + i * output_layout->size;
				data.write_number(record, output_layout, "node", inputs[i]->node);
				data.write_text(record, output_layout, "name", inputs[i]->name);
				data.write_text(record, output_layout, "path", inputs[i]->output);
				data.write_member(record, output_layout, "output_type", inputs[i]->output_type.empty() ? "Executable" : inputs[i]->output_type);
			}
			std::vector<uint64_t> frame{ 0, inputs.size(), reinterpret_cast<uintptr_t>(outputs), 0 };
			if (call_back(build, build_options, step, frame, 24)) {
				finished.insert(step.node);
			}
			else {
				passed = false;
			}
		}
		return passed;
	}

	/*
	 * A constraint (docs/types.md, Constraints): its #constraint function called with the arguments
	 * it's checked for, each type as its descriptor, and each value as a constant of its parameter's
	 * type. What its requirements find unsatisfied goes in the run.
	 */
	static bool run_constraint_evaluation(Generator& generator, Evaluation& evaluation, std::vector<Declaration*>& unchecked) {
		ConstraintRun& run = *evaluation.constraint;
		run.unsatisfied.clear();
		auto signature = run.constraint != nullptr ? static_cast<TypeInfoFunction const*>(run.constraint->value_type) : nullptr;
		if (signature == nullptr || signature->input.size() != run.types.size()) {
			report_error(ErrorCode::E4018, evaluation.file_path, run.constraint != nullptr && run.constraint->node != nullptr
				? run.constraint->node->value.line_number : 0, 0, std::format("{} takes {} arguments, not {}",
					run.constraint != nullptr ? text_of(run.constraint->name) : "the constraint",
					signature != nullptr ? signature->input.size() : 0, run.types.size()));
			return false;
		}
		CompileTimeItem item{ nullptr, nullptr, nullptr, run.constraint, nullptr };
		item.emit = [&](Generator& compiled) {
			std::vector<mlir::Value> arguments;
			if (takes_context(compiled, signature, run.constraint)) {
				arguments.push_back(compiled.state->context);
			}
			for (size_t i = 0; i < run.types.size(); ++i) {
				TypeInfo* parameter = signature->input[i].type;
				if (run.types[i] != nullptr) {
					arguments.push_back(type_descriptor(compiled, run.types[i]));
					continue;
				}
				const ConstantValue& constant = run.values[i];
				if (ConstantValue::Kind::FUNCTION == constant.kind && constant.function != nullptr) {
					arguments.push_back(LLVM::AddressOfOp::create(compiled.builder, compiled.loc, function_for(compiled, constant.function)));
					continue;
				}
				const int64_t number = ConstantValue::Kind::BOOLEAN == constant.kind ? (constant.boolean ? 1 : 0)
					: ConstantValue::Kind::ENUM_MEMBER == constant.kind ? enum_value(parameter, intern(constant.member))
					: constant.integer;
				arguments.push_back(constant_int(compiled, llvm_type(compiled, parameter), number));
			}
			LLVM::CallOp::create(compiled.builder, compiled.loc, function_for(compiled, run.constraint), arguments);
		};
		std::vector<CompileTimeItem> items{ item };
		return run_items(generator, items, &unchecked, false, &run.unsatisfied);
	}

	bool run_evaluation(ProgramInfo* program_info, const Options& options, Evaluation& evaluation,
		std::vector<Declaration*>& unchecked) {

		// Checking hasn't finished, so generating the program hasn't loaded these yet
		program_info->context->loadDialect<LLVM::LLVMDialect>();
		program_info->context->loadDialect<::hmir::HemeraDialect>();
		mlir::ModuleOp scratch = mlir::ModuleOp::create(mlir::UnknownLoc::get(program_info->context), "evaluation");
		bool ran = false;
		{
			Generator generator(program_info, scratch);
			generator.options = &options;
			generator.input_package = intern(options.input.string());
			generator.file_path = evaluation.file_path;
			ran = evaluation.constraint != nullptr ? run_constraint_evaluation(generator, evaluation, unchecked)
				: run_at_compile_time(generator, evaluation.node, evaluation.type, evaluation.checked.get(), evaluation.declaration,
					evaluation.value, &unchecked);
		}
		scratch.erase();
		return ran;
	}

	/*
	 * Module assembly with its symbols as Mach-O has them, each with a leading underscore, as LLVM gives the functions
	 * the assembly calls and defines: every symbol in it is quoted by assembly_name, and nothing else in it is quoted.
	 */
	std::string with_mach_o_names(std::string_view text) {
		std::string result;
		result.reserve(text.size() + 16);
		bool quoted = false;
		for (size_t i = 0; i < text.size(); ++i) {
			result += text[i];
			if (text[i] == '\\' && quoted && i + 1 < text.size()) {
				result += text[++i];
			}
			else if (text[i] == '"') {
				quoted = !quoted;
				if (quoted) {
					result += '_';
				}
			}
		}
		return result;
	}

	std::string assembly_name(std::string_view symbol) {
		std::string text = "\"";
		for (const char c : symbol) {
			if (c == '"' || c == '\\') {
				text += '\\';
			}
			text += c;
		}
		return text + '"';
	}

	std::string target_features(const Options& options) {
		std::string features = options.cpu_features;
		// The carrier register, which nothing else may use (docs/calling_convention.md, Carrier Register)
		if (ArchType::x86_64 == options.architecture) {
			features += features.empty() ? "+reserve-r14" : ",+reserve-r14";
		}
		if (ArchType::aarch64 == options.architecture) {
			/*
			 * ARMv8.2-A with LSE atomics unless the CPU says otherwise, like x86-64-v3 for x86. First, so the
			 * target's own features, like a kernel's -fp-armv8, come after and win
			 */
			if (options.cpu.empty() || options.cpu == "generic") {
				features = features.empty() ? "+v8.2a,+lse" : "+v8.2a,+lse," + features;
			}
			features += features.empty() ? "+reserve-x28" : ",+reserve-x28";
		}
		if (ArchType::riscv64 == options.architecture) {
			// RVA23U64 unless the CPU says otherwise, first, so the target's own features come after and win
			if (options.cpu.empty() || options.cpu == "generic") {
				auto profile = llvm::RISCVISAInfo::parseArchString("rva23u64", true);
				if (profile) {
					std::string expanded;
					for (const std::string& feature : (*profile)->toFeatures(false, false)) {
						expanded += expanded.empty() ? feature : "," + feature;
					}
					features = features.empty() ? expanded : expanded + "," + features;
				}
				else {
					llvm::consumeError(profile.takeError());
				}
			}
			features += features.empty() ? "+reserve-x27" : ",+reserve-x27";
		}
		return features;
	}

	std::string target_abi(const Options& options) {
		if (ArchType::riscv64 != options.architecture) {
			return "";
		}
		// Without D, or F, which D needs, like a kernel's code: floating point values in integer registers too
		std::string_view features = options.cpu_features;
		while (!features.empty()) {
			const size_t comma = features.find(',');
			const std::string_view feature = features.substr(0, comma);
			if (feature == "-d" || feature == "-f") {
				return "lp64";
			}
			features = comma == std::string_view::npos ? std::string_view() : features.substr(comma + 1);
		}
		return "lp64d";
	}

	/*
	 * The program's entry function, options.entry in its root package; null after reporting E5004 if there's none, or
	 * it takes parameters where only a SlopOS program's entry may (docs/compilation.md, Entry Parameters).
	 */
	static Declaration* program_entry(Generator& generator, const Options& options) {
		Declaration* entry = nullptr;
		{
			std::scoped_lock<std::mutex> lock(generator.names.mutex);
			auto iter = generator.names.declarations.find(std::make_pair(generator.input_package, intern(options.entry)));
			if (iter != generator.names.declarations.end()) {
				entry = iter->second;
			}
		}
		const bool takes_parameters = entry != nullptr && entry->value_type != nullptr
			&& TypeInfoVariant::FUNCTION == entry->value_type->variant
			&& !static_cast<TypeInfoFunction const*>(entry->value_type)->input.empty();
		if (entry == nullptr || DeclarationKind::FUNCTION != entry->kind || entry->value_type == nullptr
			|| (options.startup_code && takes_parameters && OSType::SlopOS != options.os)) {
			report_error(ErrorCode::E5004, options.input.string(), 0, 0, options.startup_code
				? std::format("a hosted program needs {} :: fn() or fn() -> int", options.entry)
				: std::format("the entry function {} isn't declared", options.entry));
			return nullptr;
		}
		return entry;
	}

	/*
	 * Under --check, what generating a program would reach, without generating it (reach_program): each function from
	 * the entry and the exports on, through what its checked body calls and names, and the top-level constants and
	 * globals those name. What generating would run at compile time as it went, it runs the same way: constants
	 * worked out by running them (executed_value), and #run expressions and statements (executed_run,
	 * executed_run_statement).
	 */
	struct Reacher {
		Generator& generator;
		std::set<Declaration*> reached;
		std::vector<Declaration*> functions;

		// A function generating would make: one with a checked body of its own, not a macro or an intrinsic.
		void function(Declaration* declaration) {
			if (declaration == nullptr || DeclarationKind::FUNCTION != declaration->kind || declaration->checked == nullptr
				|| is_macro_function(declaration) || is_intrinsic(declaration) || !reached.insert(declaration).second) {
				return;
			}
			functions.push_back(declaration);
		}

		/*
		 * A top-level constant or global: one whose value calls a function is worked out by running it, as generating
		 * does the first time it's used; another's value is walked for what it names, as generating it would.
		 */
		void value(Declaration* declaration) {
			if (declaration == nullptr || DeclarationKind::VALUE != declaration->kind || declaration->package_path == nullptr
				|| declaration->checked == nullptr || declaration->externally_initialized || !reached.insert(declaration).second) {
				return;
			}
			if (needs_execution(declaration)) {
				executed_value(generator, declaration);
				return;
			}
			FunctionState state;
			state.declaration = declaration;
			state.checked = declaration->checked.get();
			walk_with(state, definition_value(declaration->node));
		}

		void walk_with(FunctionState& state, ast::Node* node) {
			FunctionState* outer = generator.state;
			generator.state = &state;
			walk(node, nullptr);
			generator.state = outer;
		}

		// What node, under parent, names or runs, as generating it would come to it.
		void walk(ast::Node* node, const ast::Node* parent) {
			if (node == nullptr) {
				return;
			}
			if (ast::NodeType::DIRECTIVE == node->node_type) {
				// A quote is a value, and what a #run runs is compile-time code, not the program's
				if (is_text(node->value.value, "#code")) {
					return;
				}
				if (is_text(node->value.value, "#run") && !node->children.empty()) {
					if (parent != nullptr && ast::NodeType::BLOCK == parent->node_type) {
						executed_run_statement(generator, node);
					}
					else if (TypeInfo* result_type = type_at(generator, node, nullptr)) {
						executed_run(generator, node, result_type);
					}
					return;
				}
			}
			// A type, like type_of(main), is known without evaluating anything in it, so nothing in it is reached
			const CheckedNode* named = checked(generator, node);
			if (named != nullptr && ValueKind::TYPE == named->kind) {
				return;
			}
			// What it names, and the head of a name like HANDLER.handle, which checking keeps apart
			for (const CheckedNode* found : { named, head_of(generator, node) }) {
				if (found == nullptr) {
					continue;
				}
				function(found->called_declaration);
				if (found->declaration != nullptr) {
					function(found->declaration);
					value(found->declaration);
				}
			}
			for (ast::Node* child : node->children) {
				walk(child, node);
			}
		}
	};

	bool reach_program(ProgramInfo* program_info, const Options& options, mlir::ModuleOp module) {
		module.getContext()->loadDialect<LLVM::LLVMDialect>();
		module.getContext()->loadDialect<::hmir::HemeraDialect>();
		Generator generator(program_info, module);
		generator.options = &options;
		generator.input_package = intern(options.input.string());
		Reacher reacher{ generator, {}, {} };
		std::vector<Declaration*> declarations;
		{
			std::scoped_lock<std::mutex> lock(generator.names.mutex);
			for (const auto& [key, declaration] : generator.names.declarations) {
				declarations.push_back(declaration);
			}
		}
		// In the order generate_kept takes them, by name, so what's run runs in the same order every time
		sort_by_name(declarations);
		Declaration* entry = program_entry(generator, options);
		if (entry == nullptr) {
			return false;
		}
		reacher.function(entry);
		for (Declaration* declaration : declarations) {
			if (declaration->generic != nullptr || declaration->value_type == nullptr || declaration->failed
				|| !has_name_directive(declaration, "#export")) {
				continue;
			}
			reacher.function(declaration);
			reacher.value(declaration);
		}
		// Each function's body, in the order they're reached, which reaches more
		for (size_t i = 0; i < reacher.functions.size(); ++i) {
			Declaration* declaration = reacher.functions[i];
			FunctionState state;
			state.declaration = declaration;
			state.checked = declaration->checked.get();
			state.type = static_cast<TypeInfoFunction const*>(declaration->value_type);
			reacher.walk_with(state, function_body(declaration));
			// Its parameters' defaults checked with its body, which generating a call that leaves them out emits
			if (state.type != nullptr && TypeInfoVariant::FUNCTION == state.type->variant) {
				for (const FunctionInput& input : state.type->input) {
					if (input.default_value != nullptr && input.default_in_body) {
						reacher.walk_with(state, input.default_value);
					}
				}
			}
		}
		return !generator.failed;
	}

	bool generate_program(ProgramInfo* program_info, const Options& options, mlir::ModuleOp module) {
		module.getContext()->loadDialect<LLVM::LLVMDialect>();
		module.getContext()->loadDialect<::hmir::HemeraDialect>();
		Generator generator(program_info, module);
		generator.options = &options;
		generator.input_package = intern(options.input.string());
		if (options.startup_code && hosted_linux(generator)) {
			std::scoped_lock<std::mutex> lock(generator.names.mutex);
			for (const auto& [key, declaration] : generator.names.declarations) {
				if (declaration != nullptr && declaration->foreign_library != nullptr && !is_base_package(declaration->package_path)) {
					generator.c_library = true;
					break;
				}
			}
		}
		// A macOS program always links libSystem, its C library
		if (options.startup_code && hosted_mac(generator)) {
			generator.c_library = true;
		}
		Declaration* entry = nullptr;
		if (options.typed_library) {
			// A library has no entry: its #export functions are what it's for
			generate_interface(generator);
		}
		else if ((entry = program_entry(generator, options)) == nullptr) {
			return false;
		}
		if (!options.typed_library && options.startup_code) {
			generate_entry(generator, entry, OSType::Win32 == options.os);
		}
		else if (!options.typed_library) {
			// A freestanding program starts at its entry function itself
			function_for(generator, entry);
		}
		generate_kept(generator);
		while (!generator.pending.empty()) {
			Declaration* next = generator.pending.back();
			generator.pending.pop_back();
			generate_function(generator, next);
		}
		generate_library_imports(generator);
		generate_function_names(generator);
		generate_used(generator);
		finish_module(generator);
		if (options.debug_info && !generator.debug_variables.empty()) {
			// The runtime's types a debugger lays memory out by, those the program has, as package.name
			std::vector<std::pair<std::string, TypeInfo const*>> named;
			for (std::string_view name : { "CarrierBlock", "Fiber" }) {
				Declaration* found = base_declaration_named(generator, "runtime", name);
				if (found != nullptr && found->type_value != nullptr && found->type_value->complete) {
					named.emplace_back(std::format("runtime.{}", name), found->type_value);
				}
			}
			for (std::string_view name : { "FiberPool", "PoolCarrier" }) {
				Declaration* found = std_declaration_named(generator, "fiber", name);
				if (found != nullptr && found->type_value != nullptr && found->type_value->complete) {
					named.emplace_back(std::format("fiber.{}", name), found->type_value);
				}
			}
			module->setAttr(DEBUG_TABLE_ATTRIBUTE, generator.builder.getStringAttr(debug_table(generator, named)));
		}
		if (generator.failed) {
			return false;
		}
		if (mlir::failed(mlir::verify(module))) {
			report_error(ErrorCode::E5003, options.input.string(), 0, 0, "the generated MLIR isn't valid");
			return false;
		}
		return true;
	}

	/*
	 * A loop over count bytes, calling body with each index: upwards, or downwards from the end.
	 * Leaves the builder after the loop.
	 */
	static void byte_loop(llvm::IRBuilder<>& builder, llvm::Value* count, bool downwards,
		const std::function<void(llvm::Value*)>& body) {

		llvm::Function* function = builder.GetInsertBlock()->getParent();
		llvm::LLVMContext& context = function->getContext();
		llvm::BasicBlock* before = builder.GetInsertBlock();
		llvm::BasicBlock* header = llvm::BasicBlock::Create(context, "loop", function);
		llvm::BasicBlock* inside = llvm::BasicBlock::Create(context, "byte", function);
		llvm::BasicBlock* after = llvm::BasicBlock::Create(context, "done", function);
		builder.CreateBr(header);
		builder.SetInsertPoint(header);
		llvm::PHINode* remaining = builder.CreatePHI(count->getType(), 2);
		remaining->addIncoming(count, before);
		builder.CreateCondBr(builder.CreateICmpEQ(remaining, llvm::ConstantInt::get(count->getType(), 0)), after, inside);
		builder.SetInsertPoint(inside);
		llvm::Value* next = builder.CreateSub(remaining, llvm::ConstantInt::get(count->getType(), 1));
		body(downwards ? next : builder.CreateSub(count, remaining));
		remaining->addIncoming(next, builder.GetInsertBlock());
		builder.CreateBr(header);
		builder.SetInsertPoint(after);
	}

	// A function of the C library's, defined here, or its body if it's only declared.
	static llvm::Function* library_function(llvm::Module& module, llvm::StringRef name, llvm::FunctionType* type) {
		llvm::Function* function = module.getFunction(name);
		if (function == nullptr) {
			function = llvm::Function::Create(type, llvm::Function::ExternalLinkage, name, module);
		}
		// Its own loop mustn't be turned back into a call to itself
		function->addFnAttr("no-builtins");
		return function;
	}

	/*
	 * __chkstk, which code for Windows calls before taking a frame bigger than a page: Windows commits a thread's
	 * stack a page at a time as its guard page is touched, so each page of the frame is touched in order, from the
	 * top down, ending at the frame's lowest byte. Like the C library's, which Hemera doesn't link:
	 * - on x86-64 the frame's size in bytes is in rax, and it changes no register but the flags;
	 * - on AArch64 the size is in x15, in units of 16 bytes, and it changes only x16, x17 and the flags. The caller
	 *   moves the stack pointer itself afterwards.
	 */
	//SPEC: compiler-rt lib/builtins/x86_64/chkstk.S
	//SPEC: compiler-rt lib/builtins/aarch64/chkstk.S
	static void define_stack_probe(llvm::Module& module, const Options& options) {
		// UEFI's code is Windows' too, whose firmware has the stack committed already, so the probe only touches it
		if (OSType::Win32 != options.os && OSType::UEFI != options.os) {
			return;
		}
		if (ArchType::aarch64 == options.architecture) {
			module.appendModuleInlineAsm(llvm::StringRef(
				"\t.text\n"
				"\t.globl __chkstk\n"
				"\t.p2align 2\n"
				"__chkstk:\n"
				"\tlsl x16, x15, #4\n"
				"\tmov x17, sp\n"
				"\tcmp x16, #0x1000\n"
				"\tb.lo 2f\n"
				"1:\n"
				"\tsub x17, x17, #0x1000\n"
				"\tldr xzr, [x17]\n"
				"\tsub x16, x16, #0x1000\n"
				"\tcmp x16, #0x1000\n"
				"\tb.hi 1b\n"
				"2:\n"
				"\tsub x17, x17, x16\n"
				"\tldr xzr, [x17]\n"
				"\tret\n"));
			return;
		}
		if (ArchType::x86_64 != options.architecture) {
			return;
		}
		module.appendModuleInlineAsm(llvm::StringRef(
			"\t.text\n"
			"\t.globl __chkstk\n"
			"\t.p2align 4\n"
			"__chkstk:\n"
			"\tpushq %rcx\n"
			"\tpushq %rax\n"
			// The stack pointer the caller called from: above the return address and the two pushes
			"\tleaq 24(%rsp), %rcx\n"
			"\tcmpq $0x1000, %rax\n"
			"\tjb 2f\n"
			"1:\n"
			"\tsubq $0x1000, %rcx\n"
			"\torq $0, (%rcx)\n"
			"\tsubq $0x1000, %rax\n"
			"\tcmpq $0x1000, %rax\n"
			"\tja 1b\n"
			"2:\n"
			"\tsubq %rax, %rcx\n"
			"\torq $0, (%rcx)\n"
			"\tpopq %rax\n"
			"\tpopq %rcx\n"
			"\tretq\n"));
	}

	/*
	 * A copy or fill of count bytes from offset 0, a word at a time where it can be: when the
	 * pointers it touches are as aligned as each other (aligned says so) and there are at least
	 * 16 bytes, the bytes up to an 8-byte boundary one at a time, then aligned 8-byte words, then
	 * the rest; otherwise a byte at a time. Only aligned words are read and written, which every
	 * target's memory takes, AArch64's device memory before its MMU is on too. word(offset) and
	 * single(offset) do one word or byte at that offset; downwards goes from the end, for a
	 * memmove whose target is after its source. lead is the address whose alignment the words
	 * follow. Leaves the builder after it.
	 */
	static void word_loop(llvm::IRBuilder<>& builder, llvm::Value* count, llvm::Value* lead, llvm::Value* aligned, bool downwards,
		const std::function<void(llvm::Value*)>& word, const std::function<void(llvm::Value*)>& single) {

		llvm::Function* function = builder.GetInsertBlock()->getParent();
		llvm::LLVMContext& context = function->getContext();
		llvm::Type* size = count->getType();
		auto constant = [&](uint64_t value) { return llvm::ConstantInt::get(size, value); };
		llvm::BasicBlock* fast = llvm::BasicBlock::Create(context, "words", function);
		llvm::BasicBlock* slow = llvm::BasicBlock::Create(context, "bytes", function);
		llvm::BasicBlock* after = llvm::BasicBlock::Create(context, "copied", function);
		llvm::Value* big = builder.CreateICmpUGE(count, constant(16));
		builder.CreateCondBr(builder.CreateAnd(aligned, big), fast, slow);

		builder.SetInsertPoint(slow);
		byte_loop(builder, count, downwards, single);
		builder.CreateBr(after);

		// head bytes up to the boundary, words whole words, and the tail's bytes after them
		builder.SetInsertPoint(fast);
		llvm::Value* address = builder.CreatePtrToInt(lead, size);
		llvm::Value* head = builder.CreateAnd(builder.CreateSub(constant(0), address), constant(7));
		llvm::Value* words = builder.CreateLShr(builder.CreateSub(count, head), constant(3));
		llvm::Value* tail_start = builder.CreateAdd(head, builder.CreateShl(words, constant(3)));
		llvm::Value* tail = builder.CreateSub(count, tail_start);
		auto heads = [&]() { byte_loop(builder, head, downwards, single); };
		auto whole = [&]() {
			byte_loop(builder, words, downwards, [&](llvm::Value* index) {
				word(builder.CreateAdd(head, builder.CreateShl(index, constant(3))));
			});
		};
		auto tails = [&]() {
			byte_loop(builder, tail, downwards, [&](llvm::Value* index) { single(builder.CreateAdd(tail_start, index)); });
		};
		if (downwards) {
			tails();
			whole();
			heads();
		}
		else {
			heads();
			whole();
			tails();
		}
		builder.CreateBr(after);
		builder.SetInsertPoint(after);
	}

	/*
	 * memcpy, memmove, memset and memcmp, which LLVM calls for large copies even without the C
	 * library: nothing Hemera builds links a C library. The first three go a word at a time where
	 * the pointers allow (word_loop), memcmp a byte at a time.
	 */
	static void define_memory_functions(llvm::Module& module) {
		llvm::LLVMContext& context = module.getContext();
		llvm::Type* pointer = llvm::PointerType::get(context, 0);
		llvm::Type* size = llvm::Type::getInt64Ty(context);
		llvm::Type* byte = llvm::Type::getInt8Ty(context);
		llvm::Type* word = size;
		llvm::Type* i32 = llvm::Type::getInt32Ty(context);
		llvm::IRBuilder<> builder(module);
		const llvm::Align word_alignment(8);
		for (llvm::StringRef name : { "memcpy", "memmove" }) {
			llvm::Function* function = library_function(module, name, llvm::FunctionType::get(pointer, { pointer, pointer, size }, false));
			if (!function->isDeclaration()) {
				continue;
			}
			llvm::Value* target = function->getArg(0);
			llvm::Value* source = function->getArg(1);
			llvm::Value* count = function->getArg(2);
			builder.SetInsertPoint(llvm::BasicBlock::Create(context, "entry", function));
			auto copy = [&](bool downwards) {
				// The words are aligned for both when the pointers are as aligned as each other
				llvm::Value* apart = builder.CreateXor(builder.CreatePtrToInt(target, size), builder.CreatePtrToInt(source, size));
				llvm::Value* aligned = builder.CreateICmpEQ(builder.CreateAnd(apart, llvm::ConstantInt::get(size, 7)),
					llvm::ConstantInt::get(size, 0));
				word_loop(builder, count, target, aligned, downwards,
					[&](llvm::Value* offset) {
						llvm::Value* from = builder.CreateGEP(byte, source, offset);
						builder.CreateAlignedStore(builder.CreateAlignedLoad(word, from, word_alignment),
							builder.CreateGEP(byte, target, offset), word_alignment);
					},
					[&](llvm::Value* offset) {
						llvm::Value* from = builder.CreateGEP(byte, source, offset);
						builder.CreateStore(builder.CreateLoad(byte, from), builder.CreateGEP(byte, target, offset));
					});
				builder.CreateRet(target);
			};
			if (name == "memcpy") {
				copy(false);
				continue;
			}
			// memmove copies downwards when the target is after the source, so overlap is fine
			llvm::BasicBlock* upwards = llvm::BasicBlock::Create(context, "upwards", function);
			llvm::BasicBlock* downwards = llvm::BasicBlock::Create(context, "downwards", function);
			builder.CreateCondBr(builder.CreateICmpUGT(target, source), downwards, upwards);
			builder.SetInsertPoint(upwards);
			copy(false);
			builder.SetInsertPoint(downwards);
			copy(true);
		}
		llvm::Function* memset = library_function(module, "memset", llvm::FunctionType::get(pointer, { pointer, i32, size }, false));
		if (memset->isDeclaration()) {
			builder.SetInsertPoint(llvm::BasicBlock::Create(context, "entry", memset));
			llvm::Value* target = memset->getArg(0);
			llvm::Value* fill = builder.CreateTrunc(memset->getArg(1), byte);
			// The byte in each of a word's 8
			llvm::Value* fill_word = builder.CreateMul(builder.CreateZExt(fill, word), llvm::ConstantInt::get(word, 0x0101010101010101ull));
			word_loop(builder, memset->getArg(2), target, builder.getTrue(), false,
				[&](llvm::Value* offset) {
					builder.CreateAlignedStore(fill_word, builder.CreateGEP(byte, target, offset), word_alignment);
				},
				[&](llvm::Value* offset) { builder.CreateStore(fill, builder.CreateGEP(byte, target, offset)); });
			builder.CreateRet(target);
		}
		llvm::Function* memcmp = library_function(module, "memcmp", llvm::FunctionType::get(i32, { pointer, pointer, size }, false));
		if (memcmp->isDeclaration()) {
			// The difference of the first bytes that differ, as unsigned bytes, or 0
			builder.SetInsertPoint(llvm::BasicBlock::Create(context, "entry", memcmp));
			llvm::BasicBlock* differs = llvm::BasicBlock::Create(context, "differs", memcmp);
			builder.SetInsertPoint(differs);
			llvm::PHINode* left = builder.CreatePHI(i32, 1);
			llvm::PHINode* right = builder.CreatePHI(i32, 1);
			builder.CreateRet(builder.CreateSub(left, right));
			builder.SetInsertPoint(&memcmp->getEntryBlock());
			byte_loop(builder, memcmp->getArg(2), false, [&](llvm::Value* index) {
				llvm::Value* a = builder.CreateZExt(builder.CreateLoad(byte, builder.CreateGEP(byte, memcmp->getArg(0), index)), i32);
				llvm::Value* b = builder.CreateZExt(builder.CreateLoad(byte, builder.CreateGEP(byte, memcmp->getArg(1), index)), i32);
				llvm::BasicBlock* same = llvm::BasicBlock::Create(builder.getContext(), "same", memcmp);
				left->addIncoming(a, builder.GetInsertBlock());
				right->addIncoming(b, builder.GetInsertBlock());
				builder.CreateCondBr(builder.CreateICmpNE(a, b), differs, same);
				builder.SetInsertPoint(same);
			});
			builder.CreateRet(llvm::ConstantInt::get(i32, 0));
		}
	}

	// Whether anything in the module works with half floats (f16), scalars or vectors.
	static bool uses_halves(llvm::Module& module) {
		for (llvm::Function& function : module) {
			for (llvm::BasicBlock& block : function) {
				for (llvm::Instruction& instruction : block) {
					if (instruction.getType()->getScalarType()->isHalfTy()) {
						return true;
					}
					for (llvm::Value* operand : instruction.operands()) {
						if (operand->getType()->getScalarType()->isHalfTy()) {
							return true;
						}
					}
				}
			}
		}
		return false;
	}

	/*
	 * __extendhfsf2, __truncsfhf2 and __truncdfhf2, which LLVM calls to convert an f16 to an f32, and an f32 and an f64 to
	 * an f16, where the processor may not have instructions for it (x86-64 without F16C, and an f64 even with it; RISC-V
	 * without Zfh), defined only in a program that uses f16. They work on the bits alone, so a kernel built without
	 * floating-point registers has them too, and give what an instruction would: to nearest, ties to even, to infinity
	 * past the largest, to a subnormal or zero below the smallest, and a NaN stays one, quiet, with the top bits of its
	 * payload.
	 */
	static void define_half_conversions(llvm::Module& module) {
		if (!uses_halves(module)) {
			return;
		}
		llvm::LLVMContext& context = module.getContext();
		llvm::IRBuilder<> builder(module);
		llvm::Type* half = builder.getHalfTy();
		llvm::Type* single = builder.getFloatTy();
		llvm::Type* wide = builder.getDoubleTy();
		llvm::Type* i16 = builder.getInt16Ty();
		llvm::Type* i32 = builder.getInt32Ty();
		llvm::Type* i64 = builder.getInt64Ty();

		llvm::Function* extend = library_function(module, "__extendhfsf2", llvm::FunctionType::get(single, { half }, false));
		if (extend->isDeclaration()) {
			builder.SetInsertPoint(llvm::BasicBlock::Create(context, "entry", extend));
			llvm::Value* bits = builder.CreateZExt(builder.CreateBitCast(extend->getArg(0), i16), i32);
			llvm::Value* sign = builder.CreateShl(builder.CreateAnd(bits, builder.getInt32(0x8000)), 16);
			llvm::Value* exponent = builder.CreateAnd(builder.CreateLShr(bits, 10), builder.getInt32(0x1f));
			llvm::Value* fraction = builder.CreateAnd(bits, builder.getInt32(0x3ff));
			llvm::Value* wide_fraction = builder.CreateShl(fraction, 13);
			llvm::Value* normal = builder.CreateOr(builder.CreateShl(builder.CreateAdd(exponent, builder.getInt32(127 - 15)), 23), wide_fraction);
			// A subnormal is a normal number to an f32: its fraction moved up until its top bit is where the implicit one goes
			llvm::Value* moved = fraction;
			llvm::Value* moved_exponent = builder.getInt32(127 - 14);
			for (uint32_t step : { 8u, 4u, 2u, 1u }) {
				llvm::Value* fits = builder.CreateICmpULT(moved, builder.getInt32(1u << (11 - step)));
				moved = builder.CreateSelect(fits, builder.CreateShl(moved, step), moved);
				moved_exponent = builder.CreateSelect(fits, builder.CreateSub(moved_exponent, builder.getInt32(step)), moved_exponent);
			}
			llvm::Value* subnormal = builder.CreateSelect(builder.CreateICmpEQ(fraction, builder.getInt32(0)), builder.getInt32(0),
				builder.CreateOr(builder.CreateShl(moved_exponent, 23), builder.CreateShl(builder.CreateAnd(moved, builder.getInt32(0x3ff)), 13)));
			llvm::Value* quiet = builder.CreateSelect(builder.CreateICmpEQ(fraction, builder.getInt32(0)), builder.getInt32(0),
				builder.getInt32(0x400000));
			llvm::Value* special = builder.CreateOr(builder.CreateOr(builder.getInt32(0x7f800000), wide_fraction), quiet);
			llvm::Value* magnitude = builder.CreateSelect(builder.CreateICmpEQ(exponent, builder.getInt32(0)), subnormal,
				builder.CreateSelect(builder.CreateICmpEQ(exponent, builder.getInt32(0x1f)), special, normal));
			builder.CreateRet(builder.CreateBitCast(builder.CreateOr(magnitude, sign), single));
		}

		for (llvm::StringRef name : { "__truncdfhf2", "__truncsfhf2" }) {
			llvm::Type* from = name == "__truncdfhf2" ? wide : single;
			llvm::Function* truncate = library_function(module, name, llvm::FunctionType::get(half, { from }, false));
			if (!truncate->isDeclaration()) {
				continue;
			}
			builder.SetInsertPoint(llvm::BasicBlock::Create(context, "entry", truncate));
			llvm::Value* bits;
			if (from == wide) {
				bits = builder.CreateBitCast(truncate->getArg(0), i64);
			}
			else {
				/*
				 * An f32 is an f64 exactly, so both round once: its bits moved up, the exponent's bias changed, twice for an
				 * infinity's or a NaN's, which is the largest there is. A subnormal's or zero's are only made small: it rounds to 0
				 */
				llvm::Value* narrow = builder.CreateZExt(builder.CreateBitCast(truncate->getArg(0), i32), i64);
				llvm::Value* narrow_magnitude = builder.CreateAnd(narrow, builder.getInt64(0x7fffffff));
				llvm::Value* rebias = builder.CreateSelect(builder.CreateICmpUGE(narrow_magnitude, builder.getInt64(0x7f800000)),
					builder.getInt64(uint64_t{ 2 * (1023 - 127) } << 52), builder.getInt64(uint64_t{ 1023 - 127 } << 52));
				bits = builder.CreateOr(builder.CreateAdd(builder.CreateShl(narrow_magnitude, 29), rebias),
					builder.CreateShl(builder.CreateAnd(narrow, builder.getInt64(0x80000000)), 32));
			}
			llvm::Value* sign = builder.CreateAnd(builder.CreateLShr(bits, 48), builder.getInt64(0x8000));
			llvm::Value* magnitude = builder.CreateAnd(bits, builder.getInt64(0x7fffffffffffffff));
			const uint64_t smallest_normal = uint64_t{ 1023 - 14 } << 52;
			llvm::Value* is_normal = builder.CreateICmpUGE(magnitude, builder.getInt64(smallest_normal));
			/*
			 * Bits to shift out, rounding by what they were: for a normal number, from its exponent and fraction, the
			 * exponent's bias changed, so rounding up carries into it; and for a subnormal, from its significand, by enough
			 * to leave a count of 2^-24s
			 */
			llvm::Value* rebiased = builder.CreateSub(magnitude, builder.getInt64(uint64_t{ 1023 - 15 } << 52));
			llvm::Value* significand = builder.CreateOr(builder.CreateAnd(magnitude, builder.getInt64(0xfffffffffffff)),
				builder.getInt64(uint64_t{ 1 } << 52));
			llvm::Value* down = builder.CreateSub(builder.getInt64(1023 + 52 - 24), builder.CreateLShr(magnitude, 52));
			llvm::Value* down_most = builder.CreateSelect(builder.CreateICmpULT(down, builder.getInt64(63)), down, builder.getInt64(63));
			llvm::Value* source = builder.CreateSelect(is_normal, rebiased, significand);
			llvm::Value* shift = builder.CreateSelect(is_normal, builder.getInt64(42), down_most);
			llvm::Value* kept = builder.CreateLShr(source, shift);
			llvm::Value* one = builder.getInt64(1);
			llvm::Value* lost = builder.CreateAnd(source, builder.CreateSub(builder.CreateShl(one, shift), one));
			llvm::Value* tie = builder.CreateShl(one, builder.CreateSub(shift, one));
			llvm::Value* odd = builder.CreateICmpNE(builder.CreateAnd(kept, one), builder.getInt64(0));
			llvm::Value* up = builder.CreateOr(builder.CreateICmpUGT(lost, tie), builder.CreateAnd(builder.CreateICmpEQ(lost, tie), odd));
			llvm::Value* rounded = builder.CreateAdd(kept, builder.CreateZExt(up, i64));
			// 65520, halfway from the largest to what would be next, and more: infinity
			const uint64_t too_large = std::bit_cast<uint64_t>(65520.0);
			llvm::Value* finite = builder.CreateSelect(builder.CreateICmpUGE(magnitude, builder.getInt64(too_large)),
				builder.getInt64(0x7c00), rounded);
			llvm::Value* nan = builder.CreateOr(builder.CreateAnd(builder.CreateLShr(magnitude, 42), builder.getInt64(0x3ff)),
				builder.getInt64(0x7e00));
			llvm::Value* result = builder.CreateSelect(builder.CreateICmpUGT(magnitude, builder.getInt64(uint64_t{ 0x7ff } << 52)), nan, finite);
			builder.CreateRet(builder.CreateBitCast(builder.CreateTrunc(builder.CreateOr(result, sign), i16), half));
		}
	}

	// What a walk needs from the generated fiber switches and morestack, when the program has them.
	struct WalkSupport {
		llvm::Function* loop_return = nullptr;
		llvm::Function* morestack_continue = nullptr;
		// FIBER_WALK_SYMBOL's offsets, see fiber_walk_table
		std::vector<uint64_t> offsets;
		// The carrier register's name: r14 on x86-64, x28 on AArch64, x27 (s11) on RISC-V
		const char* carrier_register = "r14";
		// Whether return addresses are signed (AArch64 with control-flow integrity), so the walk strips them
		bool signed_returns = false;
		/*
		 * Where a frame's record (the caller's frame pointer, then the return address) is from its frame pointer: at
		 * it, or 16 bytes below on RISC-V, whose frame pointer is the stack pointer at entry
		 */
		int64_t record = 0;
	};

	// The carrier register's name as LLVM knows it: r14 on x86-64, x28 on AArch64, x27 (s11) on RISC-V.
	const char* carrier_register_name(const Options& options) {
		return ArchType::aarch64 == options.architecture ? "x28" : ArchType::riscv64 == options.architecture ? "x27" : "r14";
	}

	// The address offset bytes from a frame pointer, below it for a negative offset.
	static llvm::Value* record_field(llvm::IRBuilder<>& builder, llvm::Value* frame, int64_t offset) {
		return builder.CreateGEP(builder.getInt8Ty(), frame, llvm::ConstantInt::getSigned(builder.getInt64Ty(), offset));
	}

	// Where a frame's record is from its frame pointer (WalkSupport::record).
	static int64_t frame_record_offset(const Options& options) {
		return ArchType::riscv64 == options.architecture ? -16 : 0;
	}

	static WalkSupport walk_support(llvm::Module& module, const Options& options) {
		WalkSupport support;
		support.carrier_register = carrier_register_name(options);
		support.record = frame_record_offset(options);
		support.signed_returns = control_flow_integrity(options) && ArchType::aarch64 == options.architecture;
		support.loop_return = module.getFunction(FIBER_LOOP_RETURN_SYMBOL);
		support.morestack_continue = module.getFunction(MORESTACK_CONTINUE_SYMBOL);
		llvm::GlobalVariable* table = module.getGlobalVariable(FIBER_WALK_SYMBOL, true);
		auto* values = table != nullptr ? llvm::dyn_cast<llvm::ConstantDataArray>(table->getInitializer()) : nullptr;
		for (unsigned i = 0; values != nullptr && i < values->getNumElements(); ++i) {
			support.offsets.push_back(values->getElementAsInteger(i));
		}
		if (support.offsets.size() < 7) {
			support.loop_return = nullptr;
		}
		return support;
	}

	/*
	 * The walk itself, from where builder is in function: from frame start, following saved frame
	 * pointers, recording each frame's return address into addresses after the written ones, up to
	 * count, once skip have gone by; returns how many it wrote. A frame whose saved frame pointer is
	 * null is the entry function's, which end_stack_at_entry made the end of the chain, so its return
	 * address isn't recorded. A frame the fiber resume loop re-entered returns to the loop: its real
	 * return address is the running fiber's reentered_return. A body morestack ran on a new segment
	 * returns into morestack, whose own frame returns into the function's .grow: both are left out.
	 */
	/*
	 * A return address as the code it returns to, without the authentication code pointer authentication signed it
	 * with, as XPACI gives it, for a 48-bit virtual address: the bits above 47 are cleared for an address in the lower
	 * half, and set for one in the upper half, which bit 55 says. Unchanged where returns aren't signed.
	 */
	static llvm::Value* strip_authentication(llvm::IRBuilder<>& builder, const WalkSupport& support, llvm::Value* address) {
		if (!support.signed_returns) {
			return address;
		}
		llvm::Type* size = builder.getInt64Ty();
		llvm::Value* bits = builder.CreatePtrToInt(address, size);
		llvm::Value* upper = builder.CreateICmpNE(builder.CreateAnd(bits, llvm::ConstantInt::get(size, uint64_t{ 1 } << 55)),
			llvm::ConstantInt::get(size, 0));
		llvm::Value* low = builder.CreateAnd(bits, llvm::ConstantInt::get(size, 0x0000ffffffffffffull));
		llvm::Value* stripped = builder.CreateSelect(upper, builder.CreateOr(low, llvm::ConstantInt::get(size, 0xffff000000000000ull)), low);
		return builder.CreateIntToPtr(stripped, address->getType());
	}

	static void build_walk(llvm::IRBuilder<>& builder, llvm::Function* function, const WalkSupport& support, llvm::Value* start,
		llvm::Value* addresses, llvm::Value* count, llvm::Value* skip, llvm::Value* first_written) {

		llvm::LLVMContext& context = builder.getContext();
		llvm::Type* pointer = llvm::PointerType::get(context, 0);
		llvm::Type* size = llvm::Type::getInt64Ty(context);
		llvm::Type* bit = llvm::Type::getInt1Ty(context);
		llvm::BasicBlock* entry = builder.GetInsertBlock();
		llvm::BasicBlock* loop = llvm::BasicBlock::Create(context, "loop", function);
		llvm::BasicBlock* frame = llvm::BasicBlock::Create(context, "frame", function);
		llvm::BasicBlock* returned = llvm::BasicBlock::Create(context, "returned", function);
		llvm::BasicBlock* record = llvm::BasicBlock::Create(context, "record", function);
		llvm::BasicBlock* store = llvm::BasicBlock::Create(context, "store", function);
		llvm::BasicBlock* next = llvm::BasicBlock::Create(context, "next", function);
		llvm::BasicBlock* done = llvm::BasicBlock::Create(context, "done", function);
		builder.CreateBr(loop);

		// Stop at a null or misaligned frame pointer, or once addresses is full
		builder.SetInsertPoint(loop);
		llvm::PHINode* current = builder.CreatePHI(pointer, 2);
		llvm::PHINode* written = builder.CreatePHI(size, 2);
		llvm::PHINode* skipped = builder.CreatePHI(size, 2);
		llvm::PHINode* dropping = builder.CreatePHI(bit, 2);
		current->addIncoming(start, entry);
		written->addIncoming(first_written, entry);
		skipped->addIncoming(llvm::ConstantInt::get(size, 0), entry);
		dropping->addIncoming(llvm::ConstantInt::getFalse(context), entry);
		llvm::Value* misaligned = builder.CreateICmpNE(builder.CreateAnd(builder.CreatePtrToInt(current, size), 7),
			llvm::ConstantInt::get(size, 0));
		llvm::Value* stop = builder.CreateOr(builder.CreateOr(builder.CreateIsNull(current), misaligned),
			builder.CreateICmpUGE(written, count));
		builder.CreateCondBr(stop, done, frame);

		// The caller's frame pointer, then this frame's return address unless it's the entry function's
		builder.SetInsertPoint(frame);
		llvm::Value* caller = builder.CreateLoad(pointer, record_field(builder, current, support.record));
		llvm::Value* raw_return = strip_authentication(builder, support,
			builder.CreateLoad(pointer, record_field(builder, current, support.record + 8)));
		builder.CreateCondBr(builder.CreateIsNull(caller), done, returned);

		builder.SetInsertPoint(returned);
		llvm::Value* return_address = raw_return;
		if (support.loop_return != nullptr) {
			// Through the resume loop: the running fiber knows where this frame really returns
			llvm::BasicBlock* through_loop = llvm::BasicBlock::Create(context, "through_loop", function);
			llvm::BasicBlock* found = llvm::BasicBlock::Create(context, "found", function);
			llvm::BasicBlock* from = builder.GetInsertBlock();
			builder.CreateCondBr(builder.CreateICmpEQ(raw_return, support.loop_return), through_loop, found);
			builder.SetInsertPoint(through_loop);
			llvm::Function* read_register = llvm::Intrinsic::getOrInsertDeclaration(function->getParent(),
				llvm::Intrinsic::read_register, { size });
			llvm::Value* carrier_value = builder.CreateCall(read_register, { llvm::MetadataAsValue::get(context,
				llvm::MDNode::get(context, { llvm::MDString::get(context, support.carrier_register) })) });
			llvm::Value* carrier = builder.CreateIntToPtr(carrier_value, pointer);
			llvm::Value* real = strip_authentication(builder, support,
				builder.CreateLoad(pointer, builder.CreateConstGEP1_64(builder.getInt8Ty(), carrier, support.offsets[0])));
			builder.CreateBr(found);
			builder.SetInsertPoint(found);
			llvm::PHINode* chosen = builder.CreatePHI(pointer, 2);
			chosen->addIncoming(raw_return, from);
			chosen->addIncoming(real, through_loop);
			return_address = chosen;
		}
		// morestack's continuation, and then .grow's: neither is a call the program made
		llvm::Value* into_morestack = support.morestack_continue != nullptr
			? builder.CreateICmpEQ(return_address, support.morestack_continue) : static_cast<llvm::Value*>(llvm::ConstantInt::getFalse(context));
		llvm::Value* drop = builder.CreateOr(dropping, into_morestack);
		llvm::BasicBlock* checked = builder.GetInsertBlock();
		builder.CreateCondBr(drop, next, record);

		// Skipped frames count towards skip; the others go in addresses
		builder.SetInsertPoint(record);
		llvm::Value* skipping = builder.CreateICmpULT(skipped, skip);
		llvm::Value* one_more_skipped = builder.CreateAdd(skipped, llvm::ConstantInt::get(size, 1));
		builder.CreateCondBr(skipping, next, store);
		builder.SetInsertPoint(store);
		builder.CreateStore(return_address, builder.CreateGEP(pointer, addresses, written));
		llvm::Value* one_more_written = builder.CreateAdd(written, llvm::ConstantInt::get(size, 1));
		builder.CreateBr(next);

		builder.SetInsertPoint(next);
		llvm::PHINode* now_written = builder.CreatePHI(size, 3);
		now_written->addIncoming(written, checked);
		now_written->addIncoming(written, record);
		now_written->addIncoming(one_more_written, store);
		llvm::PHINode* now_skipped = builder.CreatePHI(size, 3);
		now_skipped->addIncoming(skipped, checked);
		now_skipped->addIncoming(one_more_skipped, record);
		now_skipped->addIncoming(skipped, store);
		llvm::PHINode* now_dropping = builder.CreatePHI(bit, 3);
		now_dropping->addIncoming(into_morestack, checked);
		now_dropping->addIncoming(llvm::ConstantInt::getFalse(context), record);
		now_dropping->addIncoming(llvm::ConstantInt::getFalse(context), store);
		current->addIncoming(caller, next);
		written->addIncoming(now_written, next);
		skipped->addIncoming(now_skipped, next);
		dropping->addIncoming(now_dropping, next);
		builder.CreateBr(loop);

		builder.SetInsertPoint(done);
		llvm::PHINode* result = builder.CreatePHI(size, 2);
		result->addIncoming(written, loop);
		result->addIncoming(written, frame);
		builder.CreateRet(result);
	}

	/*
	 * intrinsics.capture_fiber_stack_trace(fiber, addresses), if a program uses it: a suspended
	 * fiber's trace, where it continues first, then the walk from its innermost frame, whose return
	 * addresses fiber_suspend made real again. 0 for a fiber that isn't suspended.
	 */
	static void define_fiber_stack_walker(llvm::Module& module, const WalkSupport& support) {
		llvm::Function* walker = module.getFunction(FIBER_STACK_WALKER_SYMBOL);
		if (walker == nullptr || !walker->isDeclaration()) {
			return;
		}
		llvm::LLVMContext& context = module.getContext();
		llvm::Type* pointer = llvm::PointerType::get(context, 0);
		llvm::Type* size = llvm::Type::getInt64Ty(context);
		walker->setLinkage(llvm::GlobalValue::InternalLinkage);
		walker->addFnAttr(llvm::Attribute::NoInline);
		llvm::IRBuilder<> builder(llvm::BasicBlock::Create(context, "entry", walker));
		if (support.loop_return == nullptr) {
			// No fibers switch in this program, so none is suspended
			builder.CreateRet(llvm::ConstantInt::get(size, 0));
			return;
		}
		llvm::Value* fiber = walker->getArg(0);
		llvm::Value* addresses = walker->getArg(1);
		llvm::Value* count = walker->getArg(2);
		auto field = [&](size_t index) { return builder.CreateConstGEP1_64(builder.getInt8Ty(), fiber, support.offsets[index]); };
		llvm::Type* state_type = llvm::Type::getIntNTy(context, static_cast<unsigned>(support.offsets[3] * 8));
		llvm::Value* suspended = builder.CreateICmpEQ(builder.CreateLoad(state_type, field(2)),
			llvm::ConstantInt::get(state_type, support.offsets[4]));
		llvm::Value* room = builder.CreateICmpNE(count, llvm::ConstantInt::get(size, 0));
		llvm::BasicBlock* walk = llvm::BasicBlock::Create(context, "walk", walker);
		llvm::BasicBlock* none = llvm::BasicBlock::Create(context, "none", walker);
		builder.CreateCondBr(builder.CreateAnd(suspended, room), walk, none);
		builder.SetInsertPoint(none);
		builder.CreateRet(llvm::ConstantInt::get(size, 0));
		builder.SetInsertPoint(walk);
		llvm::Value* saved = builder.CreateLoad(pointer, field(1));
		auto from_saved = [&](size_t index) { return builder.CreateConstGEP1_64(builder.getInt8Ty(), saved, support.offsets[index]); };
		builder.CreateStore(builder.CreateLoad(pointer, from_saved(6)), addresses);
		build_walk(builder, walker, support, builder.CreateLoad(pointer, from_saved(5)), addresses, count,
			llvm::ConstantInt::get(size, 0), llvm::ConstantInt::get(size, 1));
	}

	/*
	 * capture_stack_trace's walk (docs/calling_convention.md, Walking the Stack), if a program uses
	 * it: (addresses, count, skip) -> how many were written. It starts at its caller's frame, so the
	 * first address is in the caller of the function that called capture_stack_trace, and follows the
	 * saved frame pointers. A frame whose saved frame pointer is null is the entry function's, which
	 * end_stack_at_entry made the end of the chain, so its return address isn't recorded.
	 */
	static void define_stack_walker(llvm::Module& module, const Options& options) {
		const WalkSupport support = walk_support(module, options);
		define_fiber_stack_walker(module, support);
		llvm::Function* walker = module.getFunction(STACK_WALKER_SYMBOL);
		if (walker == nullptr || !walker->isDeclaration()) {
			return;
		}
		llvm::LLVMContext& context = module.getContext();
		llvm::Type* pointer = llvm::PointerType::get(context, 0);
		llvm::Type* size = llvm::Type::getInt64Ty(context);
		walker->setLinkage(llvm::GlobalValue::InternalLinkage);
		walker->addFnAttr(llvm::Attribute::NoInline);
		walker->addFnAttr("frame-pointer", "all");
		// From the walker's caller's frame
		llvm::IRBuilder<> builder(llvm::BasicBlock::Create(context, "entry", walker));
		llvm::Value* own = builder.CreateIntrinsic(llvm::Intrinsic::frameaddress, { pointer }, { builder.getInt32(0) });
		build_walk(builder, walker, support,
			builder.CreateLoad(pointer, record_field(builder, own, support.record)), walker->getArg(0), walker->getArg(1),
			walker->getArg(2), llvm::ConstantInt::get(size, 0));
	}

	/*
	 * Make the program's entry function the end of the frame pointer chain, by clearing the frame
	 * pointer it saved: whatever called it (a bootloader, the OS) isn't Hemera code, and its frames
	 * may not follow the convention. An entry that returns, to dyld or to libc's __libc_start_main, puts
	 * the saved frame pointer back first, since its caller's epilogue restores it and may use it.
	 */
	static void end_stack_at_entry(llvm::Module& module, const Options& options) {
		llvm::Function* entry = module.getFunction(options.startup_code ? std::string(HOSTED_ENTRY_SYMBOL) : options.entry);
		if (entry == nullptr || entry->isDeclaration()) {
			return;
		}
		llvm::IRBuilder<> builder(&*entry->getEntryBlock().getFirstInsertionPt());
		llvm::Type* pointer = llvm::PointerType::get(module.getContext(), 0);
		llvm::Value* frame = builder.CreateIntrinsic(llvm::Intrinsic::frameaddress, { pointer }, { builder.getInt32(0) });
		llvm::Value* saved = record_field(builder, frame, frame_record_offset(options));
		llvm::Value* callers = builder.CreateLoad(pointer, saved);
		builder.CreateStore(llvm::ConstantPointerNull::get(llvm::PointerType::get(module.getContext(), 0)), saved);
		std::vector<llvm::ReturnInst*> returns;
		for (llvm::BasicBlock& block : *entry) {
			if (auto* returning = llvm::dyn_cast<llvm::ReturnInst>(block.getTerminator())) {
				returns.push_back(returning);
			}
		}
		for (llvm::ReturnInst* returning : returns) {
			builder.SetInsertPoint(returning);
			builder.CreateStore(callers, saved);
		}
	}

	/*
	 * The LLVM module's name, which object files keep (an ELF's file symbol): the root package's folder,
	 * not the output's name, so where the output goes doesn't change what's in it.
	 */
	static std::string module_name(const Options& options) {
		std::error_code error;
		std::filesystem::path root = std::filesystem::weakly_canonical(options.input, error);
		if (error) {
			root = options.input;
		}
		if (!std::filesystem::is_directory(root, error)) {
			root = root.stem();
		}
		const std::string name = root.filename().string();
		return name.empty() ? std::string("hemera") : name;
	}

	std::unique_ptr<llvm::Module> lower_to_llvm(mlir::ModuleOp module, llvm::LLVMContext& context, const Options& options) {
		mlir::PassManager passes(module.getContext(), mlir::ModuleOp::getOperationName());
		passes.addPass(mlir::hmir::createHemeraDefer());
		passes.addPass(mlir::hmir::createHemeraLowerControlFlow());
		if (mlir::failed(passes.run(module))) {
			report_error(ErrorCode::E5003, options.input.string(), 0, 0, "lowering HMIR failed");
			return nullptr;
		}
		mlir::DialectRegistry registry;
		mlir::registerBuiltinDialectTranslation(registry);
		mlir::registerLLVMDialectTranslation(registry);
		module.getContext()->appendDialectRegistry(registry);
		std::unique_ptr<llvm::Module> result = mlir::translateModuleToLLVMIR(module, context, module_name(options));
		if (result == nullptr) {
			report_error(ErrorCode::E5003, options.input.string(), 0, 0, "translating to LLVM IR failed");
			return result;
		}
		// The libraries #foreign functions come from, which the back end links
		if (auto libraries = module->getAttrOfType<mlir::ArrayAttr>(LIBRARIES_ATTRIBUTE)) {
			llvm::NamedMDNode* list = result->getOrInsertNamedMetadata(LIBRARIES_METADATA);
			for (mlir::Attribute library : libraries) {
				list->addOperand(llvm::MDNode::get(context, { llvm::MDString::get(context, llvm::cast<mlir::StringAttr>(library).getValue()) }));
			}
		}
		// The debug table (debug_table), for the back end to put in the debug file
		if (auto table = module->getAttrOfType<mlir::StringAttr>(DEBUG_TABLE_ATTRIBUTE)) {
			result->getOrInsertNamedMetadata(DEBUG_TABLE_METADATA)->addOperand(
				llvm::MDNode::get(context, { llvm::MDString::get(context, table.getValue()) }));
		}
		/*
		 * Debug info for PE/COFF is CodeView, which lld-link puts in a PDB; LLVM picks it by this flag,
		 * since the target triple is only set when the object file is made
		 */
		if (options.debug_info && OSType::Win32 == options.os && !result->getModuleFlag("CodeView")) {
			result->addModuleFlag(llvm::Module::Warning, "CodeView", 1);
		}
		const bool codeview = result->getModuleFlag("CodeView") != nullptr;
		const bool classic_frames = system_v_on_windows(options);
		/*
		 * Hardware control-flow integrity (docs/compilation.md, Control-Flow Integrity): LLVM's module flags, from which it
		 * also writes the ELF notes, and on AArch64 each function's attributes, which its code generation reads
		 */
		const bool cfi = control_flow_integrity(options);
		const bool cfi_aarch64 = cfi && ArchType::aarch64 == options.architecture;
		if (cfi_aarch64) {
			result->addModuleFlag(llvm::Module::Min, "branch-target-enforcement", 1);
			result->addModuleFlag(llvm::Module::Min, "sign-return-address", 1);
			result->addModuleFlag(llvm::Module::Min, "sign-return-address-all", uint32_t{ 0 });
			result->addModuleFlag(llvm::Module::Min, "sign-return-address-with-bkey", uint32_t{ 0 });
			result->addModuleFlag(llvm::Module::Min, "guarded-control-stack", 1);
		}
		else if (cfi) {
			result->addModuleFlag(llvm::Module::Min, "cf-protection-branch", 1);
			result->addModuleFlag(llvm::Module::Min, "cf-protection-return", 1);
			// RISC-V's landing pads take any label, lpad 0: Hemera's indirect branches set none
			if (ArchType::riscv64 == options.architecture) {
				result->addModuleFlag(llvm::Module::Error, "cf-branch-label-scheme", llvm::MDString::get(context, "unlabeled"));
			}
		}
		for (llvm::Function& function : *result) {
			/*
			 * On Windows, frames chain through rbp like elsewhere, without Windows' unwind information
			 * (apps/compiler/third-party/patches/llvm), and nothing below the stack pointer is kept
			 */
			if (classic_frames) {
				function.addFnAttr("classic-frame");
			}
			if (!options.red_zone || classic_frames) {
				function.addFnAttr(llvm::Attribute::NoRedZone);
			}
			// Otherwise LLVM assumes nothing is ever at address 0 and drops accesses to it
			if (options.address_zero_is_memory) {
				function.addFnAttr(llvm::Attribute::NullPointerIsValid);
			}
			/*
			 * Every frame keeps its frame pointer, so capture_stack_trace can walk the chain, and no call
			 * reuses its caller's frame, which would leave the caller out of it
			 */
			function.addFnAttr("frame-pointer", "all");
			function.addFnAttr("disable-tail-calls", "true");
			/*
			 * A landing pad after every call, where a resumed fiber is re-entered by an indirect branch; on AArch64, landing
			 * pads, return addresses signed with the stack pointer at entry, and the frame record at the top of the frame,
			 * so the resume loop can sign its own the same way (docs/calling_convention.md, Resuming)
			 */
			if (cfi) {
				function.addFnAttr("landing-pads-after-calls");
			}
			// On RISC-V, each function that saves its return address pushes it onto the shadow stack too (Zicfiss)
			if (cfi && ArchType::riscv64 == options.architecture) {
				function.addFnAttr("hw-shadow-stack");
			}
			if (cfi_aarch64) {
				function.addFnAttr("branch-target-enforcement");
				function.addFnAttr("sign-return-address", "non-leaf");
				function.addFnAttr("sign-return-address-key", "a_key");
				function.addFnAttr("frame-record-at-top");
			}
			/*
			 * No C library, so a loop that finds a string's end stays a loop, rather than becoming a call
			 * to strlen or wcslen. memcpy, memmove, memset and memcmp are defined (define_memory_functions).
			 */
			function.addFnAttr("no-builtin-strlen");
			function.addFnAttr("no-builtin-wcslen");
			/*
			 * CodeView describes each jump table, and a table optimized away still gets a reference to its
			 * label, which is never defined; switches become branches instead
			 */
			if (codeview) {
				function.addFnAttr("no-jump-tables", "true");
			}
			// A direct call has its callee's convention, which the generator only gave the callee
			for (llvm::BasicBlock& block : function) {
				for (llvm::Instruction& instruction : block) {
					auto* call = llvm::dyn_cast<llvm::CallBase>(&instruction);
					llvm::Function* callee = call != nullptr ? call->getCalledFunction() : nullptr;
					if (callee != nullptr && !callee->isIntrinsic()) {
						call->setCallingConv(callee->getCallingConv());
					}
				}
			}
		}
		define_memory_functions(*result);
		define_half_conversions(*result);
		define_stack_probe(*result, options);
		/*
		 * A UEFI application on AArch64 is Windows' code, whose functions get SEH unwind information unless they can't
		 * unwind, and Hemera's prologue, with its stack check, isn't one SEH describes: nothing of Hemera's unwinds
		 * through an exception, so none has any
		 */
		if (OSType::UEFI == options.os && ArchType::aarch64 == options.architecture) {
			for (llvm::Function& function : *result) {
				function.addFnAttr(llvm::Attribute::NoUnwind);
				function.setUWTableKind(llvm::UWTableKind::None);
			}
		}
		define_stack_walker(*result, options);
		end_stack_at_entry(*result, options);
		return result;
	}

	std::vector<std::pair<std::string, std::vector<std::string>>> folder_listings() {
		std::scoped_lock<std::mutex> lock(listings_mutex);
		return listings();
	}

	std::vector<DeclarationAsked> declarations_answered() {
		std::scoped_lock<std::mutex> lock(listings_mutex);
		return declarations_asked();
	}

	bool package_declares(const std::string& folder, std::string_view name, const Options& reading) {
		// What the files report is the target's own check's to say: kept apart here, and dropped
		ReportScope quiet;
		ReportScope* outer = report_scope();
		set_report_scope(&quiet);
		std::vector<std::string> paths;
		std::error_code error;
		for (const std::filesystem::directory_entry& entry : std::filesystem::directory_iterator(folder, error)) {
			if (entry.is_regular_file(error) && entry.path().extension() == ".hsc") {
				paths.push_back(entry.path().generic_string());
			}
		}
		std::sort(paths.begin(), paths.end());
		bool found = false;
		for (const std::string& path : paths) {
			const std::string* overlay = find_overlay(reading, path);
			std::ifstream file(overlay != nullptr ? *overlay : path, std::ios::binary);
			Allocator<> alloc;
			MyVector<Token> tokens;
			lexer::lex(file, tokens, alloc, path);
			const ast::Node* tree = parser::file(path, tokens, alloc);
			if (tree != nullptr && tree_declares(tree, name)) {
				found = true;
				break;
			}
		}
		set_report_scope(outer);
		return found;
	}

	std::vector<ProgramInfo*> loaded_program_list() {
		std::scoped_lock<std::mutex> lock(loaded_mutex);
		std::vector<ProgramInfo*> programs;
		for (const auto& [folder, loaded] : loaded_programs()) {
			programs.push_back(loaded.program);
		}
		return programs;
	}

	std::vector<std::pair<std::string, ProgramInfo*>> loaded_package_programs() {
		std::scoped_lock<std::mutex> lock(loaded_mutex);
		std::vector<std::pair<std::string, ProgramInfo*>> programs;
		for (const auto& [folder, loaded] : loaded_programs()) {
			programs.emplace_back(folder, loaded.program);
		}
		return programs;
	}

	std::string loaded_constants(const std::string& folder) {
		LoadedProgram loaded;
		{
			std::scoped_lock<std::mutex> lock(loaded_mutex);
			auto found = loaded_programs().find(folder);
			if (found == loaded_programs().end()) {
				return {};
			}
			loaded = found->second;
		}
		CompileTimeData& data = compile_time_data(loaded.program);
		Call call{ "", nullptr, nullptr, 0, nullptr, std::string(), nullptr, loaded.program, loaded.options, data };
		const std::vector<Declaration*> constants = constants_of(loaded.program, folder);
		const auto values = constant_values(call, constants);
		std::string described;
		for (size_t i = 0; i < constants.size(); ++i) {
			const auto [type, value] = values[i];
			described += std::format("{} : {} = ", text_of(constants[i]->name), type != nullptr ? to_string(type) : std::string("?"));
			const TypeInfo* base = type != nullptr ? get_base_type(type) : nullptr;
			if (value == nullptr || base == nullptr) {
				described += "?";
			}
			else if (TypeInfoVariant::STRING == base->variant) {
				described += std::format("\"{}\"", read_string(value));
			}
			else {
				// Its bytes: a value holding a pointer compares as different, which only costs a check
				for (size_t byte = 0; byte < base->size; ++byte) {
					described += std::format("{:02x}", value[byte]);
				}
			}
			described += "\n";
		}
		return described;
	}

	void reload_package(const std::string& folder, const std::vector<std::pair<std::string, std::string>>& overlays) {
		LoadedProgram old;
		{
			std::scoped_lock<std::mutex> lock(loaded_mutex);
			auto found = loaded_programs().find(folder);
			if (found == loaded_programs().end()) {
				return;
			}
			old = found->second;
		}
		// Checked afresh as it was, but reading what's given now
		LoadedProgram loaded;
		loaded.options = new Options();
		Options& options = *loaded.options;
		options.input = old.options->input;
		options.output_name = old.options->output_name;
		options.entry = old.options->entry;
		options.startup_code = old.options->startup_code;
		options.install_path = old.options->install_path;
		options.builtin_paths = old.options->builtin_paths;
		options.settings = old.options->settings;
		options.architecture = old.options->architecture;
		options.os = old.options->os;
		options.object_format = old.options->object_format;
		options.environment = old.options->environment;
		options.vendor = old.options->vendor;
		options.overlays = overlays;
		auto* context = new mlir::MLIRContext();
		context->loadDialect<mlir::BuiltinDialect>();
		context->loadDialect<mlir::func::FuncDialect>();
		context->loadDialect<::hmir::HemeraDialect>();
		auto* builder = new mlir::OpBuilder(context);
		auto* module = new mlir::ModuleOp(mlir::ModuleOp::create(builder->getUnknownLoc(), "loaded"));
		loaded.program = new ProgramInfo(context, builder, module);
		kick_off_processing(loaded.program, loaded.options);
		{
			std::scoped_lock<std::mutex> lock(loaded_mutex);
			loaded_programs()[folder] = loaded;
		}
		/*
		 * The old one freed, but its types: what the build wrote about them, while it ran, is kept by their
		 * addresses, so they're kept for as long as the compiler runs
		 */
		static std::mutex kept_types_mutex;
		static auto* kept_types = new std::vector<std::unique_ptr<TypeInfo>>();
		{
			std::scoped_lock<std::mutex> lock(kept_types_mutex);
			std::vector<std::unique_ptr<TypeInfo>>& owned = old.program->names.owned_types;
			kept_types->insert(kept_types->end(), std::make_move_iterator(owned.begin()), std::make_move_iterator(owned.end()));
			owned.clear();
		}
		mlir::ModuleOp* old_module = old.program->module;
		mlir::OpBuilder* old_builder = old.program->op_builder;
		mlir::MLIRContext* old_context = old.program->context;
		delete old.program;
		old_module->erase();
		delete old_module;
		delete old_builder;
		delete old_context;
		delete old.options;
	}
}
