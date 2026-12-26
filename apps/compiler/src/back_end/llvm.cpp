#include "back_end/back_end.h"
#include "back_end/efi_image.h"
#include "back_end/linker.h"
#include "back_end/threaded_dispatch.h"

#include <algorithm>
#include <chrono>
#include <cstdlib>
#include <filesystem>
#include <format>
#include <fstream>
#include <mutex>
#include <optional>
#include <string>
#include <system_error>
#include <thread>
#include <unordered_set>
#include <vector>

#include "error/reporting.h"
#include "middle_end/generate.h"
#include "util/logger.h"
#include "util/phase_timer.h"
#include "util/stack_size.h"

#include "llvm/Bitcode/BitcodeReader.h"
#include "llvm/Bitcode/BitcodeWriter.h"
#include "llvm/CodeGen/BasicBlockSectionsProfileReader.h"
#include "llvm/CodeGen/MachineModuleInfo.h"
#include "llvm/CodeGen/MachineFunctionAnalysis.h"
#include "llvm/CodeGen/MachineFunctionAnalysisManager.h"
#include "llvm/IR/DebugInfoMetadata.h"
#include "llvm/IR/DiagnosticHandler.h"
#include "llvm/IR/DiagnosticInfo.h"
#include "llvm/IR/InstIterator.h"
#include "llvm/IR/Instructions.h"
#include "llvm/IR/IRBuilder.h"
#include "llvm/IR/LegacyPassManager.h"
#include "llvm/IR/LLVMContext.h"
#include "llvm/IR/Module.h"
#include "llvm/IR/PassManager.h"
#include "llvm/IR/Verifier.h"
#include "llvm/Passes/PassBuilder.h"
#include "llvm/MC/MCContext.h"
#include "llvm/MC/TargetRegistry.h"
#include "llvm/Object/ModuleSymbolTable.h"
#include "llvm/Support/FileSystem.h"
#include "llvm/Support/Program.h"
#include "llvm/Support/raw_ostream.h"
#include "llvm/Support/TargetSelect.h"
#include "llvm/Support/thread.h"
#include "llvm/Target/TargetLoweringObjectFile.h"
#include "llvm/Target/TargetMachine.h"
#include "llvm/Transforms/IPO/Annotation2Metadata.h"
#include "llvm/Transforms/IPO/ForceFunctionAttrs.h"
#include "llvm/Transforms/IPO/GlobalDCE.h"
#include "llvm/Transforms/IPO/MemProfContextDisambiguation.h"
#include "llvm/Transforms/Utils/SplitModule.h"

namespace hemera {

	Backend::Backend() = default;
	Backend::~Backend() = default;

	BackendLLVM::BackendLLVM()
		: target{ nullptr }
		, target_machine{ nullptr }
	{}
	BackendLLVM::~BackendLLVM() = default;

	/*
	 * The compiler's own passes, last in a builder's optimizations: threaded dispatch. Unoptimized code
	 * keeps a switch as the comparisons it's generated as, so there it has nothing to thread.
	 */
	static void add_own_passes(llvm::PassBuilder& builder) {
		builder.registerOptimizerLastEPCallback([](llvm::ModulePassManager& passes, llvm::OptimizationLevel level, llvm::ThinOrFullLTOPhase) {
			if (level != llvm::OptimizationLevel::O0) {
				passes.addPass(llvm::createModuleToFunctionPassAdaptor(ThreadedDispatchPass()));
			}
		});
	}

	static llvm::Triple::ArchType map_arch_type(ArchType architecture) {
		switch (architecture) {
			case ArchType::arm: return llvm::Triple::ArchType::arm;
			case ArchType::aarch64: return llvm::Triple::ArchType::aarch64;
			case ArchType::aarch64_32: return llvm::Triple::ArchType::aarch64_32;
			case ArchType::riscv64: return llvm::Triple::ArchType::riscv64;
			case ArchType::x86: return llvm::Triple::ArchType::x86;
			case ArchType::x86_64: return llvm::Triple::ArchType::x86_64;
		}
		LOG_FATAL("Unexpected architecture");
	}

	static llvm::Triple::EnvironmentType map_environment_type(
		EnvironmentType environment) {

		switch (environment) {
			case EnvironmentType::UnknownEnvironment:
				return llvm::Triple::EnvironmentType::UnknownEnvironment;
			case EnvironmentType::GNU:
				return llvm::Triple::EnvironmentType::GNU;
			case EnvironmentType::GNUT64:
				return llvm::Triple::EnvironmentType::GNUT64;
			case EnvironmentType::GNUEABI:
				return llvm::Triple::EnvironmentType::GNUEABI;
			case EnvironmentType::GNUEABIT64:
				return llvm::Triple::EnvironmentType::GNUEABIT64;
			case EnvironmentType::GNUEABIHF:
				return llvm::Triple::EnvironmentType::GNUEABIHF;
			case EnvironmentType::GNUEABIHFT64:
				return llvm::Triple::EnvironmentType::GNUEABIHFT64;
			case EnvironmentType::GNUF32:
				return llvm::Triple::EnvironmentType::GNUF32;
			case EnvironmentType::GNUF64:
				return llvm::Triple::EnvironmentType::GNUF64;
			case EnvironmentType::GNUSF:
				return llvm::Triple::EnvironmentType::GNUSF;
			case EnvironmentType::GNUX32:
				return llvm::Triple::EnvironmentType::GNUX32;
			case EnvironmentType::GNUILP32:
				return llvm::Triple::EnvironmentType::GNUILP32;
			case EnvironmentType::EABI:
				return llvm::Triple::EnvironmentType::EABI;
			case EnvironmentType::EABIHF:
				return llvm::Triple::EnvironmentType::EABIHF;
			case EnvironmentType::Musl:
				return llvm::Triple::EnvironmentType::Musl;
			case EnvironmentType::MuslABI64:
				return llvm::Triple::EnvironmentType::MuslABI64;
			case EnvironmentType::MuslEABI:
				return llvm::Triple::EnvironmentType::MuslEABI;
			case EnvironmentType::MuslEABIHF:
				return llvm::Triple::EnvironmentType::MuslEABIHF;
			case EnvironmentType::MuslF32:
				return llvm::Triple::EnvironmentType::MuslF32;
			case EnvironmentType::MuslSF:
				return llvm::Triple::EnvironmentType::MuslSF;
			case EnvironmentType::MuslX32:
				return llvm::Triple::EnvironmentType::MuslX32;
			case EnvironmentType::MSVC:
				return llvm::Triple::EnvironmentType::MSVC;
			case EnvironmentType::Itanium:
				return llvm::Triple::EnvironmentType::Itanium;
		}
		LOG_FATAL("Unexpected environment type");
	}

	static llvm::Triple::ObjectFormatType map_object_format_type(
		ObjectFormatType object_format) {

		switch (object_format) {
			case ObjectFormatType::UnknownObjectFormat:
				return llvm::Triple::ObjectFormatType::UnknownObjectFormat;
			case ObjectFormatType::COFF:
				return llvm::Triple::ObjectFormatType::COFF;
			case ObjectFormatType::ELF:
				return llvm::Triple::ObjectFormatType::ELF;
			case ObjectFormatType::MachO:
				return llvm::Triple::ObjectFormatType::MachO;
		}
		LOG_FATAL("Unexpected object format type");
	}

	static llvm::OptimizationLevel map_optimization_level(
		OptimizationLevel level) {

		switch (level) {
			case OptimizationLevel::O0: return llvm::OptimizationLevel::O0;
			case OptimizationLevel::O1: return llvm::OptimizationLevel::O1;
			case OptimizationLevel::O2: return llvm::OptimizationLevel::O2;
			case OptimizationLevel::O3: return llvm::OptimizationLevel::O3;
		}
		LOG_FATAL("Unexpected optimization level");
	}

	static llvm::Triple::OSType map_os_type(OSType os) {
		switch (os) {
			case OSType::UnknownOS: return llvm::Triple::OSType::UnknownOS;
			case OSType::Darwin: return llvm::Triple::OSType::Darwin;
			case OSType::FreeBSD: return llvm::Triple::OSType::FreeBSD;
			case OSType::Linux: return llvm::Triple::OSType::Linux;
			case OSType::MacOSX: return llvm::Triple::OSType::MacOSX;
			case OSType::NetBSD: return llvm::Triple::OSType::NetBSD;
			case OSType::OpenBSD: return llvm::Triple::OSType::OpenBSD;
			// LLVM doesn't know it: code for no particular OS, in ELF
			case OSType::SlopOS: return llvm::Triple::OSType::UnknownOS;
			case OSType::UEFI: return llvm::Triple::OSType::UEFI;
			case OSType::Win32: return llvm::Triple::OSType::Win32;
		}
		LOG_FATAL("Unexpected OS type");
	}

	static llvm::Triple::SubArchType map_sub_arch_type(SubArchType subarch) {
		switch (subarch) {
			case SubArchType::NoSubArch:
				return llvm::Triple::SubArchType::NoSubArch;
			case SubArchType::ARMSubArch_v9_7a:
				return llvm::Triple::SubArchType::ARMSubArch_v9_7a;
			case SubArchType::ARMSubArch_v9_6a:
				return llvm::Triple::SubArchType::ARMSubArch_v9_6a;
			case SubArchType::ARMSubArch_v9_5a:
				return llvm::Triple::SubArchType::ARMSubArch_v9_5a;
			case SubArchType::ARMSubArch_v9_4a:
				return llvm::Triple::SubArchType::ARMSubArch_v9_4a;
			case SubArchType::ARMSubArch_v9_3a:
				return llvm::Triple::SubArchType::ARMSubArch_v9_3a;
			case SubArchType::ARMSubArch_v9_2a:
				return llvm::Triple::SubArchType::ARMSubArch_v9_2a;
			case SubArchType::ARMSubArch_v9_1a:
				return llvm::Triple::SubArchType::ARMSubArch_v9_1a;
			case SubArchType::ARMSubArch_v9:
				return llvm::Triple::SubArchType::ARMSubArch_v9;
			case SubArchType::ARMSubArch_v8_9a:
				return llvm::Triple::SubArchType::ARMSubArch_v8_9a;
			case SubArchType::ARMSubArch_v8_8a:
				return llvm::Triple::SubArchType::ARMSubArch_v8_8a;
			case SubArchType::ARMSubArch_v8_7a:
				return llvm::Triple::SubArchType::ARMSubArch_v8_7a;
			case SubArchType::ARMSubArch_v8_6a:
				return llvm::Triple::SubArchType::ARMSubArch_v8_6a;
			case SubArchType::ARMSubArch_v8_5a:
				return llvm::Triple::SubArchType::ARMSubArch_v8_5a;
			case SubArchType::ARMSubArch_v8_4a:
				return llvm::Triple::SubArchType::ARMSubArch_v8_4a;
			case SubArchType::ARMSubArch_v8_3a:
				return llvm::Triple::SubArchType::ARMSubArch_v8_3a;
			case SubArchType::ARMSubArch_v8_2a:
				return llvm::Triple::SubArchType::ARMSubArch_v8_2a;
			case SubArchType::ARMSubArch_v8_1a:
				return llvm::Triple::SubArchType::ARMSubArch_v8_1a;
			case SubArchType::ARMSubArch_v8:
				return llvm::Triple::SubArchType::ARMSubArch_v8;
			case SubArchType::ARMSubArch_v8r:
				return llvm::Triple::SubArchType::ARMSubArch_v8r;
			case SubArchType::ARMSubArch_v8m_baseline:
				return llvm::Triple::SubArchType::ARMSubArch_v8m_baseline;
			case SubArchType::ARMSubArch_v8m_mainline:
				return llvm::Triple::SubArchType::ARMSubArch_v8m_mainline;
			case SubArchType::ARMSubArch_v8_1m_mainline:
				return llvm::Triple::SubArchType::ARMSubArch_v8_1m_mainline;
			case SubArchType::ARMSubArch_v7:
				return llvm::Triple::SubArchType::ARMSubArch_v7;
			case SubArchType::ARMSubArch_v7em:
				return llvm::Triple::SubArchType::ARMSubArch_v7em;
			case SubArchType::ARMSubArch_v7m:
				return llvm::Triple::SubArchType::ARMSubArch_v7m;
			case SubArchType::ARMSubArch_v7s:
				return llvm::Triple::SubArchType::ARMSubArch_v7s;
			case SubArchType::ARMSubArch_v7k:
				return llvm::Triple::SubArchType::ARMSubArch_v7k;
			case SubArchType::ARMSubArch_v7ve:
				return llvm::Triple::SubArchType::ARMSubArch_v7ve;
			case SubArchType::ARMSubArch_v6:
				return llvm::Triple::SubArchType::ARMSubArch_v6;
			case SubArchType::ARMSubArch_v6m:
				return llvm::Triple::SubArchType::ARMSubArch_v6m;
			case SubArchType::ARMSubArch_v6k:
				return llvm::Triple::SubArchType::ARMSubArch_v6k;
			case SubArchType::ARMSubArch_v6t2:
				return llvm::Triple::SubArchType::ARMSubArch_v6t2;
			case SubArchType::ARMSubArch_v5:
				return llvm::Triple::SubArchType::ARMSubArch_v5;
			case SubArchType::ARMSubArch_v5te:
				return llvm::Triple::SubArchType::ARMSubArch_v5te;
			case SubArchType::ARMSubArch_v4t:
				return llvm::Triple::SubArchType::ARMSubArch_v4t;
			case SubArchType::AArch64SubArch_arm64e:
				return llvm::Triple::SubArchType::AArch64SubArch_arm64e;
			case SubArchType::AArch64SubArch_arm64ec:
				return llvm::Triple::SubArchType::AArch64SubArch_arm64ec;
			case SubArchType::AArch64SubArch_lfi:
				return llvm::Triple::SubArchType::AArch64SubArch_lfi;
		}
		LOG_FATAL("Unexpected subarch type");
	}

	static llvm::Triple::VendorType map_vendor_type(VendorType vendor) {
		switch (vendor) {
			case VendorType::UnknownVendor:
				return llvm::Triple::VendorType::UnknownVendor;
			case VendorType::Apple:
				return llvm::Triple::VendorType::Apple;
			case VendorType::PC:
				return llvm::Triple::VendorType::PC;
			case VendorType::AMD:
				return llvm::Triple::VendorType::AMD;
			case VendorType::Intel:
				return llvm::Triple::VendorType::Intel;
		}
		LOG_FATAL("Unexpected vendor type");
	}

	void BackendLLVM::destroy() {

	}

	/*
	 * The functions whose frames are larger than the target's max_frame_size (docs/compilation.md, Freestanding
	 * Programs). LLVM measures each frame once it's laid out, and reports one larger than its function's
	 * warn-stack-size, from whichever thread generates it, so they're kept here and reported as errors after.
	 */
	struct LargeFrames {
		struct Frame {
			std::string function;
			// Where the function is, from its debug info; empty without any
			std::string file;
			unsigned line = 0;
			uint64_t size = 0;
		};
		std::mutex mutex;
		std::vector<Frame> frames;
	};

	// What a context reports about a frame too large, kept in frames; anything else is LLVM's usual handling.
	class FrameSizeHandler : public llvm::DiagnosticHandler {
	public:
		explicit FrameSizeHandler(LargeFrames& frames) : frames(frames) {}

		bool handleDiagnostics(const llvm::DiagnosticInfo& info) override {
			auto* stack = llvm::dyn_cast<llvm::DiagnosticInfoStackSize>(&info);
			if (stack == nullptr) {
				return false;
			}
			LargeFrames::Frame frame{ stack->getFunction().getName().str(), std::string(), 0, stack->getStackSize() };
			if (const llvm::DISubprogram* subprogram = stack->getFunction().getSubprogram()) {
				frame.file = (std::filesystem::path(subprogram->getDirectory().str()) / subprogram->getFilename().str()).string();
				frame.line = subprogram->getLine();
			}
			std::scoped_lock<std::mutex> lock(frames.mutex);
			frames.frames.push_back(std::move(frame));
			return true;
		}

	private:
		LargeFrames& frames;
	};

	/*
	 * How many parts to generate machine code for at once: one for a small module, since splitting costs a
	 * copy of the module for each part, and for an object file asked for on its own (-c), which is one file.
	 */
	static unsigned code_generation_parts(const Options& options, const llvm::Module& module) {
		// Instructions a part should have at least, to be worth a thread
		constexpr size_t PART_INSTRUCTIONS = 2500;
		constexpr unsigned MOST_PARTS = 8;
		if (options.build_extent < BuildExtent::LINK) {
			return 1;
		}
		size_t instructions = 0;
		for (const llvm::Function& function : module) {
			instructions += function.getInstructionCount();
		}
		const unsigned threads = std::max(1u, std::thread::hardware_concurrency());
		return static_cast<unsigned>(std::clamp<size_t>(instructions / PART_INSTRUCTIONS, 1, std::min(MOST_PARTS, threads)));
	}

	/*
	 * A simplified module's late optimizations and machine code, done in parts at once (like LLVM's splitCodeGen,
	 * for LTO): split by function, with what each part uses from another made external, each part written as
	 * bitcode and read back into a context of its own, since a context can't be shared between threads, then
	 * given its own target machine, optimized function by function (the second half of the default pipeline,
	 * after inlining has been done across the whole module) and generated into its object file. Module-level
	 * assembly goes in the first part. Which part a function goes in depends only on the module, so the program
	 * is the same every time.
	 */
	static bool generate_in_parts(const llvm::Target* target, const llvm::TargetMachine* machine, llvm::Module& module,
		unsigned parts, llvm::OptimizationLevel level, std::string_view output_name, std::vector<std::string>& objects,
		LargeFrames* frames) {

		/*
		 * The module's assembly, which goes in the first part, defines functions others call, like #foreign
		 * functions' shims and fibers' switches, without making them global, since one object file had them all
		 */
		std::string globals;
		// The assembler's own labels, which stay local: .L on ELF, L (and l, for the linker's) on Mach-O
		const bool mach_o = module.getTargetTriple().isOSBinFormatMachO();
		llvm::ModuleSymbolTable::CollectAsmSymbols(module, [&](llvm::StringRef name, llvm::object::BasicSymbolRef::Flags flags) {
			const bool local = (flags & (llvm::object::BasicSymbolRef::SF_Global | llvm::object::BasicSymbolRef::SF_Undefined)) == 0;
			const bool label = name.starts_with(".L") || (mach_o && (name.starts_with("L") || name.starts_with("l")));
			if (local && !name.empty() && !label) {
				globals += std::format("\t.globl {}\n", assembly_name(name.str()));
			}
		});
		if (!globals.empty()) {
			module.appendModuleInlineAsm(globals);
		}

		std::vector<llvm::SmallString<0>> bitcode;
		llvm::SplitModule(module, parts, [&](std::unique_ptr<llvm::Module> part) {
			llvm::SmallString<0> buffer;
			llvm::raw_svector_ostream stream(buffer);
			llvm::WriteBitcodeToFile(*part, stream);
			bitcode.push_back(std::move(buffer));
		}, false);

		// Each part's object file, opened first, so one that can't be written is reported as the whole one's is
		std::vector<std::unique_ptr<llvm::raw_fd_ostream>> destinations;
		for (size_t i = 0; i < bitcode.size(); ++i) {
			objects.push_back(std::format("{}.part{}.o", output_name, i));
			std::error_code error;
			destinations.push_back(std::make_unique<llvm::raw_fd_ostream>(objects[i], error, llvm::sys::fs::OF_None));
			if (error) {
				report_error(ErrorCode::E6000, objects[i], 0, 0, error.message());
				return false;
			}
		}
		std::vector<std::string> errors(bitcode.size());
		std::vector<llvm::thread> threads;
		for (size_t i = 0; i < bitcode.size(); ++i) {
			threads.emplace_back(std::optional<unsigned>(CODE_GENERATION_STACK_BYTES), [&, i]() {
				llvm::LLVMContext context;
				if (frames != nullptr) {
					context.setDiagnosticHandler(std::make_unique<FrameSizeHandler>(*frames));
				}
				llvm::Expected<std::unique_ptr<llvm::Module>> part = llvm::parseBitcodeFile(
					llvm::MemoryBufferRef(llvm::StringRef(bitcode[i].data(), bitcode[i].size()), "part"), context);
				if (!part) {
					errors[i] = llvm::toString(part.takeError());
					return;
				}
				std::unique_ptr<llvm::TargetMachine> part_machine(target->createTargetMachine(machine->getTargetTriple(),
					machine->getTargetCPU(), machine->getTargetFeatureString(), machine->Options, machine->getRelocationModel(),
					machine->getCodeModel(), machine->getOptLevel()));
				if (level != llvm::OptimizationLevel::O0) {
					llvm::LoopAnalysisManager loops;
					llvm::FunctionAnalysisManager functions;
					llvm::CGSCCAnalysisManager call_graph;
					llvm::ModuleAnalysisManager modules;
					llvm::PassBuilder builder(context, part_machine.get());
					add_own_passes(builder);
					builder.registerModuleAnalyses(modules);
					builder.registerCGSCCAnalyses(call_graph);
					builder.registerFunctionAnalyses(functions);
					builder.registerLoopAnalyses(loops);
					builder.crossRegisterProxies(loops, functions, call_graph, modules);
					builder.buildModuleOptimizationPipeline(level, llvm::ThinOrFullLTOPhase::None).run(**part, modules);
				}
				llvm::legacy::PassManager passes;
				if (part_machine->addPassesToEmitFile(passes, *destinations[i], nullptr, llvm::CodeGenFileType::ObjectFile)) {
					errors[i] = "the target can't generate an object file";
					return;
				}
				passes.run(**part);
				destinations[i]->flush();
			});
		}
		for (llvm::thread& thread : threads) {
			thread.join();
		}
		// The first, since the parts fail alike, like all their files being in a folder that isn't there
		for (const std::string& error : errors) {
			if (!error.empty()) {
				report_error(ErrorCode::E5001, output_name, 0, 0, error);
				return false;
			}
		}
		return true;
	}

	/*
	 * With a max_frame_size, each function is generated with it as its warn-stack-size, and each frame larger is an
	 * error, at the function when there's debug info to say where it is.
	 */
	bool BackendLLVM::generate_object_file(const Options& options,
		llvm::Module& module, std::string_view output_name) {

		if (options.max_frame_size == 0) {
			return generate(options, module, output_name, nullptr);
		}
		const std::string limit = std::to_string(options.max_frame_size);
		for (llvm::Function& function : module) {
			if (!function.isDeclaration()) {
				function.addFnAttr("warn-stack-size", limit);
			}
		}
		LargeFrames frames;
		llvm::LLVMContext& context = module.getContext();
		std::unique_ptr<llvm::DiagnosticHandler> previous = context.getDiagnosticHandler();
		context.setDiagnosticHandler(std::make_unique<FrameSizeHandler>(frames));
		const bool generated = generate(options, module, output_name, &frames);
		context.setDiagnosticHandler(std::move(previous));
		// By function, since parts generated at once find them in any order
		std::sort(frames.frames.begin(), frames.frames.end(), [](const LargeFrames::Frame& a, const LargeFrames::Frame& b) {
			return a.function < b.function;
		});
		for (const LargeFrames::Frame& frame : frames.frames) {
			report_error(ErrorCode::E6001, frame.file.empty() ? std::string(output_name) : frame.file, frame.line, 0,
				std::format("{}'s stack frame is {} bytes, more than the target's max_frame_size of {}", frame.function,
					frame.size, options.max_frame_size));
		}
		return generated && frames.frames.empty();
	}

	/*
	 * A fuzzing build's coverage (docs/testing.md, Fuzzing): a counter for each basic block, bumped where the block
	 * starts, all in one array, which intrinsics.coverage_counters gives as a view through COVERAGE_SYMBOL. Done before
	 * optimizing, so the counters are of the code as written, and so nothing folds the view's empty initializer. A
	 * program that never asks for the counters isn't instrumented.
	 */
	// The most constants instrument_coverage gives the fuzzer, the first found; a program with more has them in its own code
	static constexpr size_t MAX_COVERAGE_CONSTANTS = 4096;

	static void instrument_coverage(llvm::Module& module) {
		llvm::GlobalVariable* view = module.getGlobalVariable(COVERAGE_SYMBOL, true);
		auto* view_type = view != nullptr ? llvm::dyn_cast<llvm::StructType>(view->getValueType()) : nullptr;
		if (view_type == nullptr || view_type->getNumElements() != 2) {
			return;
		}
		std::vector<llvm::BasicBlock*> blocks;
		for (llvm::Function& function : module) {
			if (function.isDeclaration() || function.hasFnAttribute(llvm::Attribute::Naked)) {
				continue;
			}
			for (llvm::BasicBlock& block : function) {
				if (block.getFirstInsertionPt() != block.end()) {
					blocks.push_back(&block);
				}
			}
		}
		llvm::Type* byte = llvm::Type::getInt8Ty(module.getContext());
		auto* array_type = llvm::ArrayType::get(byte, std::max<size_t>(blocks.size(), 1));
		auto* counters = new llvm::GlobalVariable(module, array_type, false, llvm::GlobalValue::InternalLinkage,
			llvm::ConstantAggregateZero::get(array_type), "hemera.coverage_counters");
		for (size_t i = 0; i < blocks.size(); ++i) {
			llvm::IRBuilder<> builder(&*blocks[i]->getFirstInsertionPt());
			llvm::Value* counter = builder.CreateConstInBoundsGEP2_64(array_type, counters, 0, i);
			llvm::Value* count = builder.CreateLoad(byte, counter);
			builder.CreateStore(builder.CreateAdd(count, llvm::ConstantInt::get(byte, 1)), counter);
		}
		// A view is its count, then where its elements are
		view->setInitializer(llvm::ConstantStruct::get(view_type,
			{ llvm::ConstantInt::get(view_type->getElementType(0), blocks.size()), counters }));
		/*
		 * And the integer constants it compares with for equality, or switches on, a dictionary for the fuzzer to put in
		 * its inputs, as no change of a byte or two at random comes on a magic number
		 */
		llvm::GlobalVariable* constants_view = module.getGlobalVariable(COVERAGE_CONSTANTS_SYMBOL, true);
		auto* constants_type = constants_view != nullptr ? llvm::dyn_cast<llvm::StructType>(constants_view->getValueType()) : nullptr;
		if (constants_type == nullptr || constants_type->getNumElements() != 2) {
			return;
		}
		std::vector<uint64_t> found;
		std::unordered_set<uint64_t> known;
		auto add = [&](const llvm::ConstantInt* constant) {
			if (constant == nullptr || found.size() >= MAX_COVERAGE_CONSTANTS) {
				return;
			}
			const unsigned bits = constant->getBitWidth();
			if (bits != 8 && bits != 16 && bits != 32 && bits != 64) {
				return;
			}
			const uint64_t number = constant->getZExtValue();
			// 0 and 1 are where any input starts, and what every byte flipped comes on
			if (number > 1 && known.insert(number).second) {
				found.push_back(number);
			}
		};
		for (llvm::Function& function : module) {
			for (llvm::Instruction& instruction : llvm::instructions(function)) {
				if (auto* compare = llvm::dyn_cast<llvm::ICmpInst>(&instruction); compare != nullptr && compare->isEquality()) {
					add(llvm::dyn_cast<llvm::ConstantInt>(compare->getOperand(0)));
					add(llvm::dyn_cast<llvm::ConstantInt>(compare->getOperand(1)));
				}
				else if (auto* choice = llvm::dyn_cast<llvm::SwitchInst>(&instruction)) {
					for (const auto& option : choice->cases()) {
						add(option.getCaseValue());
					}
				}
			}
		}
		llvm::Type* word = llvm::Type::getInt64Ty(module.getContext());
		auto* table_type = llvm::ArrayType::get(word, std::max<size_t>(found.size(), 1));
		std::vector<llvm::Constant*> elements;
		for (uint64_t number : found) {
			elements.push_back(llvm::ConstantInt::get(word, number));
		}
		if (elements.empty()) {
			elements.push_back(llvm::ConstantInt::get(word, 0));
		}
		auto* table = new llvm::GlobalVariable(module, table_type, true, llvm::GlobalValue::InternalLinkage,
			llvm::ConstantArray::get(table_type, elements), "hemera.coverage_constant_table");
		constants_view->setInitializer(llvm::ConstantStruct::get(constants_type,
			{ llvm::ConstantInt::get(constants_type->getElementType(0), found.size()), table }));
	}

	bool BackendLLVM::generate(const Options& options, llvm::Module& module, std::string_view output_name, LargeFrames* frames) {
		if (!options.fuzz.empty() || options.coverage) {
			instrument_coverage(module);
		}
		// Optimize the IR

		module.setTargetTriple(target_machine->getTargetTriple());
		module.setDataLayout(target_machine->createDataLayout());
		libraries.clear();
		debug_table.clear();
		if (llvm::NamedMDNode* table = module.getNamedMetadata(DEBUG_TABLE_METADATA)) {
			if (table->getNumOperands() == 1 && table->getOperand(0)->getNumOperands() == 1) {
				if (auto* bytes = llvm::dyn_cast<llvm::MDString>(table->getOperand(0)->getOperand(0))) {
					debug_table = bytes->getString().str();
				}
			}
		}
		if (llvm::NamedMDNode* list = module.getNamedMetadata(LIBRARIES_METADATA)) {
			for (llvm::MDNode* library : list->operands()) {
				if (library->getNumOperands() == 1) {
					if (auto* name = llvm::dyn_cast<llvm::MDString>(library->getOperand(0))) {
						libraries.push_back(name->getString().str());
					}
				}
			}
		}

		//NOTE(ches) the order is important here
		llvm::LoopAnalysisManager loop_analysis_manager;
		llvm::FunctionAnalysisManager function_analysis_manager;
		llvm::CGSCCAnalysisManager call_graph_analysis_manager;
		llvm::ModuleAnalysisManager module_analysis_manager;

		// With the target machine, so the passes cost things as the target does: what's worth inlining or
		// vectorizing, and whether functions with different #target_features can be inlined into each other
		llvm::PassBuilder pass_builder(module.getContext(), target_machine);
		add_own_passes(pass_builder);

		pass_builder.registerModuleAnalyses(module_analysis_manager);
		pass_builder.registerCGSCCAnalyses(call_graph_analysis_manager);
		pass_builder.registerFunctionAnalyses(function_analysis_manager);
		pass_builder.registerLoopAnalyses(loop_analysis_manager);
		pass_builder.crossRegisterProxies(loop_analysis_manager,
			function_analysis_manager,
			call_graph_analysis_manager,
			module_analysis_manager
		);

		llvm::OptimizationLevel optimization_level =
			map_optimization_level(options.optimization_level);

		/*
		 * A large module: simplified whole, inlining across all of it, with the functions that leaves unused
		 * dropped, then optimized function by function and generated in parts at once
		 */
		objects.clear();
		if (const unsigned parts = code_generation_parts(options, module); parts > 1) {
			if (optimization_level != llvm::OptimizationLevel::O0) {
				llvm::ModulePassManager simplification;
				simplification.addPass(llvm::MemProfRemoveInfo());
				simplification.addPass(llvm::Annotation2MetadataPass());
				simplification.addPass(llvm::ForceFunctionAttrsPass());
				simplification.addPass(pass_builder.buildModuleSimplificationPipeline(optimization_level, llvm::ThinOrFullLTOPhase::None));
				simplification.addPass(llvm::GlobalDCEPass());
				PhaseTimer timer(options.time_phases, std::format("  simplify the whole of {}", std::filesystem::path(output_name).filename().string()));
				simplification.run(module, module_analysis_manager);
			}
			PhaseTimer timer(options.time_phases, std::format("  optimize and assemble {} in {} parts", std::filesystem::path(output_name).filename().string(), parts));
			return generate_in_parts(target, target_machine, module, parts, optimization_level, output_name, objects, frames);
		}

		llvm::ModulePassManager module_pass_manager =
			pass_builder.buildPerModuleDefaultPipeline(optimization_level);
		objects.push_back(std::string(output_name));

		// Setup the IR output
		std::error_code error_code;
		llvm::raw_fd_ostream destination(output_name, error_code,
			llvm::sys::fs::OF_None);
		// Like a folder that isn't there: reported, rather than writing to a stream that never opened
		if (error_code) {
			report_error(ErrorCode::E6000, output_name, 0, 0, error_code.message());
			return false;
		}
		/*
		 * The optimizations, then machine code through LLVM's legacy code generation pipeline, as for the parts and as
		 * llc does by default. The new pass manager's is still being ported, X86's included, and has differed from it:
		 * with LLVM 24 the context given it had to be the machine code's own, and it crashed computing live intervals
		 * while two build targets were generated at once
		 */
		module_pass_manager.run(module, module_analysis_manager);
		llvm::legacy::PassManager passes;
		if (target_machine->addPassesToEmitFile(passes, destination, nullptr, llvm::CodeGenFileType::ObjectFile)) {
			report_error(ErrorCode::E5001, output_name, 0, 0, "the target can't generate an object file");
			return false;
		}
		passes.run(module);
		destination.flush();
		return true;
	}

	bool BackendLLVM::initialize(const Options& options) {
		// Once for the process, since a build's targets may be generated at the same time (build.cpp)
		static std::once_flag registered;
		std::call_once(registered, [] {
			llvm::InitializeAllTargetInfos();
			llvm::InitializeAllTargets();
			llvm::InitializeAllTargetMCs();
			llvm::InitializeAllAsmPrinters();
			// For inline assembly, which intrinsics compile to
			llvm::InitializeAllAsmParsers();
		});

		llvm::Triple::ArchType arch_type = map_arch_type(options.architecture);
		llvm::Triple::SubArchType sub_arch_type =
			map_sub_arch_type(options.subarchitecture);
		llvm::Triple::VendorType vendor_type = map_vendor_type(options.vendor);
		llvm::Triple::OSType os_type = map_os_type(options.os);
		llvm::Triple::EnvironmentType environment_type =
			map_environment_type(options.environment);
		llvm::Triple::ObjectFormatType object_format_type =
			map_object_format_type(options.object_format);

		target_triple = new llvm::Triple(
			arch_type,
			sub_arch_type,
			vendor_type,
			os_type,
			environment_type,
			object_format_type
		);
		// macOS's oldest version, which decides what the code generator may use, like thread-local variables
		if (llvm::Triple::MacOSX == os_type) {
			target_triple->setOSName(std::string("macosx") + MAC_MINIMUM_VERSION);
		}

		std::string target_lookup_error;
		target = llvm::TargetRegistry::lookupTarget(*target_triple,
				target_lookup_error);

		if (!target_lookup_error.empty()) {
			report_error(ErrorCode::E5000, options.output_name, 0, 0,
				target_lookup_error);
			return false;
		}

		std::string cpu = options.cpu;
		std::string features = target_features(options);
		llvm::TargetOptions opts;
		// RISC-V's ABI, its floats and doubles in registers (docs/calling_convention.md)
		opts.MCOptions.ABIName = target_abi(options);
		llvm::Reloc::Model reloc_model = TargetRelocationModel::Static == options.relocation_model
			? llvm::Reloc::Model::Static : llvm::Reloc::Model::PIC_;
		std::optional<llvm::CodeModel::Model> code_model;
		switch (options.code_model) {
		case TargetCodeModel::Default:
			break;
		case TargetCodeModel::Small:
			code_model = llvm::CodeModel::Small;
			break;
		case TargetCodeModel::Kernel:
			code_model = llvm::CodeModel::Kernel;
			break;
		case TargetCodeModel::Medium:
			code_model = llvm::CodeModel::Medium;
			break;
		case TargetCodeModel::Large:
			code_model = llvm::CodeModel::Large;
			break;
		}

		target_machine = target->createTargetMachine(
			*target_triple, cpu, features, opts, reloc_model, code_model
		);

		return true;
	}

	// lld-link's arguments, for PE/COFF: a hosted program starts at the entry the compiler generates, which needs only kernel32.
	static std::vector<std::string> coff_arguments(const Options& options, const std::vector<std::string>& libraries) {
		// /Brepro: no link time in the program or its PDB, so the same program builds to the same bytes every time
		std::vector<std::string> args{ "/Brepro" };
		// Folders to find them in, given with --library-path or a target's library_paths, before lld-link's own
		for (const std::filesystem::path& folder : options.library_paths) {
			args.push_back(std::format("/libpath:{}", folder.string()));
		}
		// Each #foreign function's library, by its import library
		for (const std::string& library : libraries) {
			args.push_back(std::format("{}.lib", library));
		}
		if (options.debug_info) {
			/*
			 * The PDB named in the program by its file's name alone, and the sources in it as the program names them
			 * (relative, under ".", rather than made absolute with the folder the compiler ran in), so where the
			 * sources were doesn't change the PDB, or the program's reference to it
			 */
			args.insert(args.end(), { "/debug", "/pdbaltpath:%_PDB%", "/pdbsourcepath:." });
		}
		if (options.typed_library) {
			// A typed library (docs/compilation.md, Typed Libraries): no entry, and its interface record found by name
			args.insert(args.end(), { "/dll", "/noentry", "/export:hemera_interface,DATA", "/nodefaultlib", "kernel32.lib" });
		}
		else if (options.startup_code && OSType::UEFI == options.os) {
			// A UEFI application (docs/compilation.md, UEFI Applications): the firmware starts it at the entry, with nothing to link
			args.insert(args.end(), { std::format("/entry:{}", HOSTED_ENTRY_SYMBOL), "/subsystem:efi_application", "/nodefaultlib" });
		}
		else if (options.startup_code) {
			args.insert(args.end(), { std::format("/entry:{}", HOSTED_ENTRY_SYMBOL), "/subsystem:console", "/nodefaultlib", "kernel32.lib" });
		}
		else {
			args.insert(args.end(), { std::format("/entry:{}", options.entry), "/nodefaultlib" });
		}
		// A UEFI application keeps the name it's given, like BOOTX64.EFI
		args.push_back(OSType::UEFI == options.os ? std::format("/out:{}", options.output_name)
			: std::format("/out:{}.{}", options.output_name, options.typed_library ? "dll" : "exe"));
		switch (options.architecture) {
		case ArchType::arm:
			args.push_back("/machine:arm");
			break;
		case ArchType::aarch64:
		case ArchType::aarch64_32:
			args.push_back("/machine:arm64");
			break;
		case ArchType::riscv64:
			// lld-link has no RISC-V: a UEFI program for it is an ELF made into a PE (docs/compilation.md, UEFI)
			break;
		case ArchType::x86:
			args.push_back("/machine:x86");
			break;
		case ArchType::x86_64:
			args.push_back("/machine:x64");
			break;
		}
		return args;
	}

	/*
	 * ld.lld's arguments, for ELF: static, without the C runtime, and a position-independent executable for
	 * position-independent code, like a relocatable kernel.
	 */
	static std::vector<std::string> elf_arguments(const Options& options, const std::vector<std::string>& libraries,
		const std::string& output_name, bool strip) {
		/*
		 * A hosted Linux program with #foreign libraries links C dynamically, against the sysroot's
		 * libraries, and starts through libc; any other is static, with no C library
		 */
		const bool links_c = options.startup_code && OSType::Linux == options.os && !libraries.empty();
		std::vector<std::string> args{ "-nostdlib" };
		/*
		 * RISC-V objects keep their assembler's temporary labels, like .Lpcrel_hi0, as local symbols, for the linker's
		 * relaxation; the output has none, so a stack trace's address is named by its function, not a label in it
		 */
		if (ArchType::riscv64 == options.architecture) {
			args.push_back("--discard-locals");
		}
		if (options.typed_library) {
			/*
			 * A typed library (docs/compilation.md, Typed Libraries): shared, its references to itself bound within
			 * it and nothing left undefined, so its only relocations are relative ones, and its entry its interface
			 * record, where the runtime's loader looks
			 */
			args.insert(args.end(), { "-shared", "-Bsymbolic", "-z", "defs", "-e", "hemera_interface" });
			if (strip) {
				args.push_back("--strip-debug");
			}
			args.insert(args.end(), { "-o", output_name });
			return args;
		}
		if (OSType::UEFI == options.os && options.startup_code) {
			/*
			 * A UEFI application lld-link can't link (docs/compilation.md, UEFI Applications): a position-independent
			 * ELF whose only relocations are relative ones, each segment on pages of its own from 0x1000 up, leaving the
			 * first page for the image's headers, which write_efi_image makes into the image. Its base is the image's,
			 * a page below the ELF's headers
			 */
			args.insert(args.end(), { "-pie", "--no-dynamic-linker", "-z", "separate-loadable-segments", "-z", "norelro",
				"--image-base=0x1000", "--defsym=__ImageBase=__ehdr_start-0x1000", "-e", std::string(HOSTED_ENTRY_SYMBOL),
				"--strip-debug", "-o", output_name });
			return args;
		}
		if (links_c) {
			const char* loader = ArchType::aarch64 == options.architecture ? "/lib/ld-linux-aarch64.so.1"
				: ArchType::riscv64 == options.architecture ? "/lib/ld-linux-riscv64-lp64d.so.1" : "/lib64/ld-linux-x86-64.so.2";
			args.insert(args.end(), { "-dynamic-linker", loader });
			if (!options.sysroot.empty()) {
				args.insert(args.end(), { "-L", options.sysroot.string() });
			}
			args.push_back("-lc");
		}
		else {
			args.push_back("-static");
		}
		for (const std::filesystem::path& folder : options.library_paths) {
			args.insert(args.end(), { "-L", folder.string() });
		}
		// Each #foreign function's library
		for (const std::string& library : libraries) {
			if (!links_c || library != "c") {
				args.push_back(std::format("-l{}", library));
			}
		}
		/*
		 * A position-independent executable relocates itself, which freestanding programs like a
		 * relocatable kernel do; a hosted one has no C library to do it, so it's linked at a fixed address
		 */
		if (TargetRelocationModel::PositionIndependent == options.relocation_model
			&& (!options.startup_code || OSType::SlopOS == options.os)) {
			// A SlopOS program's loader relocates it, as Limine does a kernel
			args.insert(args.end(), { "-pie", "--no-dynamic-linker" });
		}
		const bool linux_start = options.startup_code && OSType::Linux == options.os
			&& (ArchType::x86_64 == options.architecture || ArchType::aarch64 == options.architecture
			|| ArchType::riscv64 == options.architecture);
		args.insert(args.end(), { "-e", linux_start ? LINUX_START_SYMBOL : options.startup_code ? HOSTED_ENTRY_SYMBOL : options.entry });
		if (!options.linker_script.empty()) {
			args.insert(args.end(), { "-T", options.linker_script.string() });
		}
		if (strip) {
			args.push_back("--strip-debug");
		}
		args.insert(args.end(), { "-o", output_name });
		return args;
	}

	/*
	 * ld64.lld's arguments, for Mach-O: a hosted macOS program, which dyld starts at its LC_MAIN, the entry, after
	 * libSystem has set itself up, or a typed library, each linked against libSystem's stubs in the SDK given as the
	 * sysroot. Nothing else is linked yet, which link reports.
	 */
	static std::vector<std::string> macho_arguments(const Options& options, const std::vector<std::string>& libraries) {
		std::vector<std::string> args{ "-arch", ArchType::aarch64 == options.architecture ? "arm64" : "x86_64",
			// The oldest macOS it runs on, and the SDK it's built with, which only has to be at least that
			"-platform_version", "macos", MAC_MINIMUM_VERSION, MAC_MINIMUM_VERSION };
		if (!options.sysroot.empty()) {
			args.insert(args.end(), { "-syslibroot", options.sysroot.string() });
		}
		for (const std::filesystem::path& folder : options.library_paths) {
			args.insert(args.end(), { "-L", folder.string() });
		}
		// libSystem is C's library, its maths and threads included, and the system's calls
		args.push_back("-lSystem");
		bool others = false;
		for (const std::string& library : libraries) {
			if (library != "c" && library != "m" && library != "pthread" && library != "System") {
				args.push_back(std::format("-l{}", library));
				others = true;
			}
		}
		if (others && !options.typed_library) {
			/*
			 * Where dyld looks for a library whose install name starts with @rpath, as most that aren't the system's do (the
			 * Vulkan loader): beside the program, in its bundle, then where installers put them
			 */
			for (const char* folder : { "@executable_path", "@executable_path/../Frameworks", "/usr/local/lib" }) {
				args.insert(args.end(), { "-rpath", folder });
			}
		}
		if (options.typed_library) {
			/*
			 * A typed library (docs/compilation.md, Typed Libraries): a dylib, which dyld loads where dlopen is told, so its
			 * install name only says what it's called; nothing is left undefined, and dlsym finds its interface record.
			 * Without chained fixups, its pointers are in the file as they were linked, which --check-interface reads
			 */
			const std::string file = std::filesystem::path(options.output_name).filename().string();
			args.insert(args.end(), { "-dylib", "-install_name", std::format("@executable_path/{}", file), "-undefined", "error",
				"-no_fixup_chains", "-o", options.output_name });
			return args;
		}
		// Mach-O's symbols have a leading underscore
		args.insert(args.end(), { "-e", std::format("_{}", HOSTED_ENTRY_SYMBOL), "-o", options.output_name });
		return args;
	}

	/*
	 * Whether the program's debug info goes in a file of its own (docs/compilation.md, Debug Info): a SlopOS program's
	 * does, so the program is loaded without it and a debugger is given it.
	 */
	static bool splits_debug_info(const Options& options) {
		return options.debug_info && options.startup_code && OSType::SlopOS == options.os
			&& ObjectFormatType::ELF == options.object_format && !options.typed_library;
	}

	/*
	 * The debug file (docs/compilation.md, Debug Info): "HDBG", the version (u16) and 2 bytes of 0, the size of the ELF
	 * that follows (u64), the program linked with its DWARF, then the debug table, if the program has one. Its ELF is
	 * read from linked, which is removed.
	 */
	/*
	 * Deletes a file the build just wrote, like the linker's, returning whether it's gone. Something else can hold a new
	 * file open for a moment, like an antivirus scan, so a failed delete is tried again for about a second.
	 */
	static bool remove_written(const std::string& path) {
		for (int attempt = 0; attempt < 20; ++attempt) {
			std::error_code error;
			std::filesystem::remove(path, error);
			if (!error) {
				return true;
			}
			std::this_thread::sleep_for(std::chrono::milliseconds(50));
		}
		return false;
	}

	static void write_debug_file(const std::string& linked, const std::string& output_name, const std::string& table) {
		std::ifstream in(linked, std::ios::binary);
		const std::string elf((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
		in.close();
		if (!remove_written(linked)) {
			report_warning(WarningCode::W7000, linked, 0, 0, "the program linked with its debug info, once in the debug file, "
				"couldn't be deleted");
		}
		const std::string path = std::filesystem::path(output_name).replace_extension(".debug").string();
		std::ofstream out(path, std::ios::binary | std::ios::trunc);
		std::string header = "HDBG";
		const uint64_t size = elf.size();
		header.push_back(1);
		header.append(3, '\0');
		for (size_t i = 0; i < 8; ++i) {
			header.push_back(static_cast<char>((size >> (8 * i)) & 0xff));
		}
		out << header << elf << table;
		if (!out) {
			report_error(ErrorCode::E6000, path, 0, 0, "the debug file couldn't be written");
		}
	}

	/*
	 * The linker run directly, rather than through a shell, which on Windows starts cmd.exe first: about 60 ms
	 * of every build. The linker is found on the PATH, unless the target names one by its path.
	 */
	void BackendLLVM::link(const Options& options,
		std::string_view object_file) {

		// What generate_object_file wrote, in order, or the object asked for
		const std::vector<std::string> files = objects.empty() ? std::vector<std::string>{ std::string(object_file) } : objects;
		std::string linker;
		std::vector<std::string> args;
		// A program whose debug info is split is linked twice: with its DWARF, for the debug file, then without
		const bool split = splits_debug_info(options);
		const std::string with_debug = options.output_name + ".with-debug";
		std::vector<std::string> debug_args;
		// A UEFI application linked as an ELF is made into its image afterwards, from the ELF beside it
		const bool efi_image = ObjectFormatType::ELF == options.object_format && OSType::UEFI == options.os && options.startup_code;
		const std::string efi_elf = options.output_name + ".elf";
		if (ObjectFormatType::ELF == options.object_format) {
			linker = "ld.lld";
			args = elf_arguments(options, libraries, efi_image ? efi_elf : options.output_name, !options.debug_info || split);
			if (split) {
				debug_args = elf_arguments(options, libraries, with_debug, false);
			}
		}
		else if (ObjectFormatType::COFF == options.object_format) {
			linker = "lld-link";
			args = coff_arguments(options, libraries);
		}
		else if (ObjectFormatType::MachO == options.object_format && (options.startup_code || options.typed_library)
			&& (OSType::MacOSX == options.os || OSType::Darwin == options.os)
			&& (ArchType::aarch64 == options.architecture || ArchType::x86_64 == options.architecture)) {
			linker = "ld64.lld";
			args = macho_arguments(options, libraries);
		}
		else if (ObjectFormatType::MachO == options.object_format) {
			report_error(ErrorCode::E7000, object_file, 0, 0,
				"of Mach-O outputs, only hosted macOS programs and typed libraries for AArch64 and x86-64 can be linked yet");
			return;
		}
		else {
			report_error(ErrorCode::E7000, object_file, 0, 0, "only ELF, PE/COFF and Mach-O outputs can be linked yet");
			return;
		}
		args.insert(args.end(), files.begin(), files.end());
		debug_args.insert(debug_args.end(), files.begin(), files.end());
		// The target's own, given the same arguments: a path, made absolute by add_target, or a name to find beside the
		// compiler or on the PATH (find_linker)
		if (!options.linker.empty()) {
			linker = options.linker;
		}
		llvm::ErrorOr<std::string> program = find_linker(linker);
		if (!program) {
			report_error(ErrorCode::E7000, object_file, 0, 0, std::format("{} isn't beside the compiler or on the PATH", linker));
		}
		else {
			auto run = [&](const std::vector<std::string>& given) {
				std::vector<llvm::StringRef> argv{ *program };
				for (const std::string& arg : given) {
					argv.push_back(arg);
				}
				std::string message;
				const int result = llvm::sys::ExecuteAndWait(*program, argv, std::nullopt, {}, 0, 0, &message);
				if (result != 0) {
					if (message.empty()) {
						report_error(ErrorCode::E7000, object_file, 0, 0);
					}
					else {
						report_error(ErrorCode::E7000, object_file, 0, 0, message);
					}
				}
				return result == 0;
			};
			const bool linked = run(args);
			if (linked && split && run(debug_args)) {
				write_debug_file(with_debug, options.output_name, debug_table);
			}
			if (linked && efi_image) {
				std::string error;
				if (!write_efi_image(efi_elf, options.output_name, error)) {
					report_error(ErrorCode::E7000, efi_elf, 0, 0, std::format("the UEFI image couldn't be made: {}", error));
				}
				else if (!remove_written(efi_elf)) {
					report_warning(WarningCode::W7000, efi_elf, 0, 0, "the ELF the UEFI image was made from couldn't be deleted");
				}
			}
		}

		for (const std::string& file : files) {
			if (!remove_written(file)) {
				report_error(ErrorCode::E7001, file, 0, 0);
			}
		}

	}

}
