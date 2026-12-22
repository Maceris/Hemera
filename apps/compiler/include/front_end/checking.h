#pragma once

#include <algorithm>
#include <filesystem>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include "front_end/walk.h"

namespace hemera {

	struct Options;

	/*
	 * Type checking of expressions and statements (checking.cpp): function bodies, constants'
	 * values, and parameters' defaults (docs/operators.md, docs/control_flow.md, docs/functions.md).
	 */

	/// <summary>
	/// What an expression is.
	/// </summary>
	enum class ValueKind : uint8_t {
		/// <summary>
		/// A value of type.
		/// </summary>
		VALUE,
		/// <summary>
		/// A type, like int or Pair[int, string], used where a value can be: size_of(int).
		/// </summary>
		TYPE,
		/// <summary>
		/// Literals that take the type they're used as: 5, 0.5, "text", true.
		/// </summary>
		UNTYPED_INTEGER,
		UNTYPED_FLOAT,
		UNTYPED_STRING,
		UNTYPED_BOOLEAN,
		/// <summary>
		/// A character, like 'a': a char, or a u8 where one is wanted (docs/types.md, Implicit Casting).
		/// </summary>
		UNTYPED_CHARACTER,
		/// <summary>
		/// A number with an imaginary part, like 1 + 2i, which takes the complex or quaternion type it's used as;
		/// one with a j or k part only a quaternion.
		/// </summary>
		UNTYPED_COMPLEX,
		UNTYPED_QUATERNION,
		/// <summary>
		/// null, which any pointer, cstring or optional can be.
		/// </summary>
		NULL_VALUE,
		/// <summary>
		/// No value: a call to a function without results, or void.
		/// </summary>
		NOTHING,
		/// <summary>
		/// A call's several results.
		/// </summary>
		RESULTS,
		/// <summary>
		/// An imported package, before .Name.
		/// </summary>
		PACKAGE,
		/// <summary>
		/// A function that's generic, before its call binds it.
		/// </summary>
		GENERIC_FUNCTION,
		/// <summary>
		/// A builtin function, like size_of.
		/// </summary>
		BUILTIN_FUNCTION,
		/// <summary>
		/// A union's variant, like Shape.Circle, before its values.
		/// </summary>
		VARIANT,
		/// <summary>
		/// Something already reported as an error: anything goes with it, so one mistake gives one error.
		/// </summary>
		POISONED,
	};

	struct Value {
		ValueKind kind = ValueKind::POISONED;
		/// <summary>
		/// For VALUE, its type; for TYPE, the type it is; for VARIANT, the union.
		/// </summary>
		TypeInfo* type = nullptr;
		/// <summary>
		/// A location: a variable, field, element or what a pointer points to, which & can take.
		/// </summary>
		bool is_location = false;
		/// <summary>
		/// A location that can be assigned to.
		/// </summary>
		bool is_mutable = false;
		/// <summary>
		/// For a location whose type differs from what's stored there, what is: a relative pointer, read as
		/// the pointer it holds (docs/types.md, Relative Pointers), which & points to.
		/// </summary>
		TypeInfo* stored_type = nullptr;
		/// <summary>
		/// The context or part of it, which can never be changed (docs/control_flow.md).
		/// </summary>
		bool is_context = false;
		/// <summary>
		/// A call to a #never_returns function.
		/// </summary>
		bool never_returns = false;
		std::vector<TypeInfo*> results;
		/// <summary>
		/// What a name referred to, for a GENERIC_FUNCTION, or a VALUE that's a function.
		/// </summary>
		Declaration* declaration = nullptr;
		/// <summary>
		/// For PACKAGE, its path; for BUILTIN_FUNCTION, its name.
		/// </summary>
		InternedString name = nullptr;
		/// <summary>
		/// For VARIANT, which one.
		/// </summary>
		size_t variant = 0;
		/// <summary>
		/// Generic arguments given explicitly, like f[int], before the call.
		/// </summary>
		std::vector<TypeInfo*> generic_arguments;
		/// <summary>
		/// For an explicit argument that's a value (its type in generic_arguments is null), the value.
		/// </summary>
		std::vector<ConstantValue> generic_values;
		/// <summary>
		/// The local a name is, by where it was defined, or null for anything else.
		/// </summary>
		const void* local = nullptr;
		/// <summary>
		/// For a call's result: the function type called, and the function (an instance, for a
		/// generic one), or null for a function value.
		/// </summary>
		TypeInfoFunction const* called = nullptr;
		Declaration* called_declaration = nullptr;
		/// <summary>
		/// For UNTYPED_INTEGER, its value when it's known, like a literal's or its negation's, which
		/// has to be in range of the integer type it becomes.
		/// </summary>
		bool integer_known = false;
		bool integer_negative = false;
		uint64_t integer_magnitude = 0;
		/// <summary>
		/// For an untyped integer that's ~ of a known one that isn't negative, like ~0xff: that one, which decides whether
		/// it fits an integer type, worked out in that type, so ~0xff is a u64's 0xffff_ffff_ffff_ff00 (docs/operators.md).
		/// </summary>
		bool complement = false;
		uint64_t complemented = 0;
		/// <summary>
		/// A secret: of a #secret type, or worked out from one (docs/memory.md, Secrets).
		/// </summary>
		bool is_secret = false;
		/// <summary>
		/// A swizzle of a variable array with no letter repeated, like v.xy, which multiple assignment stores through,
		/// element by element, though it isn't a place & can take (docs/types.md, Arrays as Vectors).
		/// </summary>
		bool swizzle_target = false;
	};

	/// <summary>
	/// What the checker found at one node of a body, for generating its code.
	/// </summary>
	struct CheckedNode {
		ValueKind kind = ValueKind::POISONED;
		TypeInfo* type = nullptr;
		/// <summary>
		/// For a relative pointer's place, the relative pointer stored there, which type is read as.
		/// </summary>
		TypeInfo* stored_type = nullptr;
		Declaration* declaration = nullptr;
		const void* local = nullptr;
		TypeInfoFunction const* called = nullptr;
		Declaration* called_declaration = nullptr;
		size_t variant = 0;
		/// <summary>
		/// For a name's head, the child its steps start at: 2 after package.Name, otherwise 0.
		/// </summary>
		size_t next = 0;
		/// <summary>
		/// For an untyped integer whose value is known, like 512 / 4, that value, generated as one
		/// constant of the type it becomes.
		/// </summary>
		bool integer_known = false;
		bool integer_negative = false;
		uint64_t integer_magnitude = 0;
	};

	/// <summary>
	/// A checked function body: what each expression is, by node. A value inside a chain like
	/// a.b(c)[d] is at the node after it: the member's name, the (, the [, or the ^.
	/// </summary>
	struct CheckedBody {
		/// <summary>
		/// By node, and a named result's local by its entry in the function's type, which isn't a node
		/// (is_node tells them apart).
		/// </summary>
		std::unordered_map<const ast::Node*, CheckedNode> nodes;
		/// <summary>
		/// What a name alone is, before what follows it like .b(c), by the name's node; and for a
		/// cast, the type it converts to.
		/// </summary>
		std::unordered_map<const ast::Node*, CheckedNode> heads;
		/// <summary>
		/// Each parameter's local, in order, and each named result's (null for an unnamed one).
		/// </summary>
		std::vector<const void*> parameters;
		std::vector<const void*> outputs;

		/// <summary>
		/// Whether a key of nodes is an AST node, rather than a named result's entry in the type.
		/// </summary>
		bool is_node(const ast::Node* key) const {
			return std::find(outputs.begin(), outputs.end(), static_cast<const void*>(key)) == outputs.end();
		}
		/// <summary>
		/// How deep in the function's scopes each local is defined: 1 for parameters, and more for
		/// each block in. A variable lives as long as its scope (docs/memory.md, Pointers to the Stack).
		/// </summary>
		std::unordered_map<const void*, size_t> local_depths;
		/// <summary>
		/// In an instance, the values of its generic list that aren't parameters, like capacity in
		/// fn[T, capacity: usize]: locals that are constants, by where they're declared.
		/// </summary>
		std::unordered_map<const void*, ConstantValue> generic_constants;
		/// <summary>
		/// The values of the integer constants the body names that only compile-time code gives, like N :: #run f() or
		/// S :: size_of(T): only those a bounds proof that failed without them wanted (check_bounds).
		/// </summary>
		std::unordered_map<const struct Declaration*, int64_t> computed_constants;
		/// <summary>
		/// What each compiler.satisfies worked out, by its call's node (docs/types.md, Constraints).
		/// </summary>
		std::unordered_map<const ast::Node*, bool> satisfied;
		/// <summary>
		/// Each assignment target that's a swizzle stored through, like v.xy in v.xy = 1, 2, by its node: how many
		/// elements it is, which the assignment's values go to in turn (docs/types.md, Arrays as Vectors).
		/// </summary>
		std::unordered_map<const ast::Node*, uint32_t> swizzle_targets;
		/// <summary>
		/// The type of each value an assignment discards, by its _ (FunctionInfo.discards).
		/// </summary>
		std::unordered_map<const ast::Node*, TypeInfo*> discards;
		/// <summary>
		/// Each integer division or remainder whose divisor the bounds prover proved at least 1 every time it's reached,
		/// by its operator's node (a / b, or a /= b and the like), so it needs no check for 0 (docs/operators.md). The
		/// value says whether the divisor was also proven at most what its type holds, so it can't be -1 either, and
		/// a signed division needs nothing for MIN / -1. A division that isn't here keeps its checks.
		/// </summary>
		std::unordered_map<const ast::Node*, bool> nonzero_divisors;
		/// <summary>
		/// For a call to a function with parameters after a variadic one, which parameter each positional argument went
		/// to, by its call's node; a call without it gives a variadic the rest (docs/functions.md, Variable Arguments).
		/// </summary>
		std::unordered_map<const ast::Node*, std::vector<uint32_t>> argument_parameters;
		/// <summary>
		/// The locals that can be assigned to, like x := 0, by their keys (where each is defined), for the name index,
		/// which says whether each can change; only kept while the program is indexed, and empty otherwise.
		/// </summary>
		std::unordered_set<const void*> mutable_locals;
		/// <summary>
		/// The program's nodes made while compiling, which say where code #insert put in the body came from,
		/// for reporting errors in it there (report_at).
		/// </summary>
		const ast::NodeStore* made = nullptr;
	};

	/// <summary>
	/// Reports an error at a node: where it's written in file_path, or for code #insert put there, where
	/// the code was written, with each place it was inserted (docs/compilation.md, Code Values).
	/// </summary>
	// An origin's #insert sites, as a diagnostic gives them (Diagnostic::inserted), the first first.
	std::vector<DiagnosticSite> diagnostic_sites(const ast::Origin& origin);

	void report_at(ErrorCode code, const std::string& file_path, const ast::NodeStore* made, const ast::Node* where,
		std::string_view details = "");

	/// <summary>
	/// Where code #insert put somewhere was inserted, each place, the last first, to follow an error's details.
	/// </summary>
	std::string inserted_note(const ast::Origin& origin);

	// A function's parameter, as its FUNCTION node writes it.
	struct SignatureParameter {
		// Its name, or null for one written as a type alone
		InternedString name = nullptr;
		/// <summary>
		/// Its name's node, which keys it as a local.
		/// </summary>
		ast::Node* node = nullptr;
		// Its type as written, or null when it has none written, like factor := 3
		ast::Node* type = nullptr;
		bool has_default = false;
		bool is_varargs = false;
		// Its default's expression, when it has one
		ast::Node* default_value = nullptr;
	};

	// A FUNCTION node's parameters, in order, each name of several written with one type its own.
	std::vector<SignatureParameter> parameters_of(ast::Node* function);

	/// <summary>
	/// Checks a function's body, once its signature is resolved, with its generic parameters bound
	/// for an instance.
	/// </summary>
	Progress check_body(WorkThreadData& executor, Declaration* function);

	/// <summary>
	/// Checks the defaults of a declared function type, like an alias's, where it's declared
	/// (docs/functions.md, Defaults in Function Types).
	/// </summary>
	Progress check_type_defaults(WorkThreadData& executor, Declaration* type);

	/// <summary>
	/// The type of a constant's value, or for a literal, what kind of untyped value it is.
	/// </summary>
	Progress check_constant(Walk& walk, ast::Node* value, TypeInfo* expected, Value& result,
		CheckedBody* record_into = nullptr);

	/*
	 * The type of a parameter's default, checked as a constant is, for a parameter with no type of its own, like
	 * location := #caller_location: a default can be #caller_location, which nothing else can.
	 */
	Progress check_default_type(Walk& walk, ast::Node* value, Value& result);

	/// <summary>
	/// A top-level #assert (docs/directives.md): its condition, a compile-time constant, is true.
	/// </summary>
	Progress check_top_level_assert(WorkThreadData& executor, const FileLocation& file, ast::Node* node);

	/// <summary>
	/// Checks compile-time code in the walk's scope, recording what it found in record, for running it, and
	/// gives its value's type (null for nothing). FAILED once it reported errors.
	/// </summary>
	Progress check_compile_time_expression(Walk& walk, ast::Node* expression, CheckedBody* record, TypeInfo*& type);

	/// <summary>
	/// Checks the expression of a top-level #run, recording what it found in record, for running it.
	/// </summary>
	Progress check_top_level_run(WorkThreadData& executor, const FileLocation& file, ast::Node* expression,
		CheckedBody* record);

	/// <summary>
	/// The type a value has where nothing else decides it: 5 is an int, 0.5 an f64; null if it
	/// has none.
	/// </summary>
	TypeInfo* usual_type(const Value& value);

	/// <summary>
	/// A function definition's body, or null for a declaration without one (---).
	/// </summary>
	ast::Node* function_body(const Declaration* function);

	/*
	 * The file #file_data(path) names, in a file at including_file: path is relative to that
	 * file's folder (docs/directives.md, Values). Empty if the argument isn't a string literal.
	 */
	std::filesystem::path file_data_path(std::string_view including_file, const ast::Node* directive);
	/// <summary>
	/// A function's documentation comment, if it has one, checked against it, once: each param tag naming one of its
	/// parameters, each tparam tag one of its generic parameters, and, given its type, a return tag for each of its
	/// results at most, a named one's naming it; then, after_body, each error tag one of the variants of its Result's
	/// error type (E4041). name is its name's node, and function its fn node. options say how the file is read, for the
	/// fixes a report has; may be null, for none.
	/// </summary>
	void check_function_documentation(std::string_view file, const ast::Node* name, ast::Node* function, const TypeInfoFunction* type,
		bool after_body, const Options* options = nullptr);
}
