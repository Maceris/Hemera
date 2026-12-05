#pragma once

#include <memory>
#include <vector>

#include "cmd_line/options.h"
#include "front_end/info.h"

#include "llvm/IR/LLVMContext.h"
#include "llvm/IR/Module.h"
#include "mlir/IR/BuiltinOps.h"

namespace hemera {

	/// <summary>
	/// Generates the program's code as MLIR (the LLVM dialect, with HMIR's structured control flow),
	/// from the entry function, main, and everything it uses: functions, instances and constants.
	/// Adds an entry point for hosted programs, which gives main a context and returns its exit code.
	/// </summary>
	/// <returns>Whether it worked, having reported anything that didn't.</returns>
	bool generate_program(ProgramInfo* program_info, const Options& options, mlir::ModuleOp module);

	/// <summary>
	/// What a check (--check) does in generate_program's place: reaches what generating would, from the entry and the
	/// #export declarations on, through what each checked body calls and names, and runs at compile time what generating
	/// would run as it reached it, constants worked out by running them and #run in functions, reporting what those
	/// report. It emits no MLIR into module, so it doesn't report what only generating finds: what code generation
	/// can't do yet (E5002), or MLIR that isn't valid (E5003). A program's missing entry is reported (E5004).
	/// </summary>
	/// <returns>Whether it worked, having reported anything that didn't.</returns>
	bool reach_program(ProgramInfo* program_info, const Options& options, mlir::ModuleOp module);

	/// <summary>
	/// The target's CPU features, as LLVM takes them: the options', and on x86-64 the carrier register
	/// kept for itself. A #target_features function adds its own to these.
	/// </summary>
	std::string target_features(const Options& options);
	// The target's ABI, as LLVM names it: lp64d on RISC-V, and empty, the target's own, elsewhere.
	std::string target_abi(const Options& options);
	// The carrier register's name as LLVM knows it: r14 on x86-64, x28 on AArch64, x27 (s11) on RISC-V.
	const char* carrier_register_name(const Options& options);

	/*
	 * symbol as assembly text names it: in double quotes, with " and \ escaped, so a name with any characters, like
	 * one with a dot or a letter outside ASCII, is one symbol to the assembler wherever it's written.
	 */
	std::string assembly_name(std::string_view symbol);
	/// <summary>
	/// Module assembly with each quoted symbol given Mach-O's leading underscore.
	/// </summary>
	std::string with_mach_o_names(std::string_view text);

	/// <summary>
	/// Runs an evaluation's compile-time code while the program is still being checked
	/// (docs/compilation.md, Compile-Time Execution), keeping its result in the evaluation. If functions or
	/// constants it reaches aren't checked yet, lists them in unchecked and returns false, reporting
	/// nothing; it's run again once they are.
	/// </summary>
	/// <returns>Whether it ran, having reported anything that went wrong.</returns>
	bool run_evaluation(ProgramInfo* program_info, const Options& options, Evaluation& evaluation,
		std::vector<Declaration*>& unchecked);

	/// <summary>
	/// Lowers the generated MLIR: expands defers, lowers HMIR's control flow to branches, and
	/// translates the module to LLVM IR.
	/// </summary>
	/// <returns>The LLVM module, or null after reporting why it failed.</returns>
	std::unique_ptr<llvm::Module> lower_to_llvm(mlir::ModuleOp module, llvm::LLVMContext& context,
		const Options& options);

	/// <summary>
	/// The symbol a hosted program starts at, which the linker is told about.
	/// </summary>
	constexpr const char* HOSTED_ENTRY_SYMBOL = "hemera_entry";
	// Where a hosted program for Linux starts, which calls HOSTED_ENTRY_SYMBOL and exits with its result
	constexpr const char* LINUX_START_SYMBOL = "_start";
	// The oldest macOS a program for it runs on (docs/compilation.md, Linking), as its triple and the linker are told
	constexpr const char* MAC_MINIMUM_VERSION = "13.0";
	// What intrinsics.capture_stack_trace calls, defined by lower_to_llvm
	constexpr const char* STACK_WALKER_SYMBOL = "hemera_capture_stack_trace";
	// What intrinsics.capture_fiber_stack_trace calls, defined by lower_to_llvm
	constexpr const char* FIBER_STACK_WALKER_SYMBOL = "hemera.fiber_stack_walker";
	/*
	 * What the walks need from the generated fiber switches and morestack, when a program has them:
	 * the resume loop's return address, morestack's, and a table of offsets (see fiber_walk_table).
	 */
	constexpr const char* FIBER_LOOP_RETURN_SYMBOL = "hemera.fiber_loop_return";
	constexpr const char* MORESTACK_CONTINUE_SYMBOL = "hemera.morestack_continue";
	constexpr const char* FIBER_WALK_SYMBOL = "hemera.fiber_walk";
	/*
	 * What intrinsics.coverage_counters reads, a view of the program's coverage counters: empty as generated, and filled
	 * in by the back end's instrument_coverage in a fuzzing build (docs/testing.md, Fuzzing)
	 */
	constexpr const char* COVERAGE_SYMBOL = "hemera.coverage";
	// What intrinsics.coverage_constants reads, a view of the constants the program compares with, filled in the same way
	constexpr const char* COVERAGE_CONSTANTS_SYMBOL = "hemera.coverage_constants";
	/*
	 * The libraries #foreign functions come from: the MLIR module's attribute, then the LLVM module's
	 * named metadata, a string each, which the back end links.
	 */
	constexpr const char* LIBRARIES_ATTRIBUTE = "hmir.libraries";
	constexpr const char* LIBRARIES_METADATA = "hemera.libraries";
	/*
	 * The debug table (docs/compilation.md, Debug Info), its bytes: the MLIR module's string attribute, then the LLVM
	 * module's named metadata, one string, which the back end writes in the debug file.
	 */
	constexpr const char* DEBUG_TABLE_ATTRIBUTE = "hmir.debug_table";
	constexpr const char* DEBUG_TABLE_METADATA = "hemera.debug_table";
}
