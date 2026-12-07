#pragma once

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

#include "memory/allocator.h"

namespace hemera {

	namespace arg_parse {

		constexpr size_t constexpr_strlen(const char* str) {
			size_t length = 0;
			while (str[length] != '\0') {
				++length;
			}
			return length;
		}

		enum Option {
			ARCHITECTURE,
			CODE_MODEL,
			CPU,
			CPU_FEATURES,
			DEBUG_INFO,
			ENTRY,
			GENERATE_ALL,
			ENVIRONMENT,
			HELP,
			INSTALL_PATH,
			JOBS,
			CACHE,
			NO_CACHE,
			LINKER_SCRIPT,
			SYSROOT,
			LIBRARY_PATH,
			LIST,
			ADDRESS_ZERO_IS_MEMORY,
			CONTROL_FLOW_INTEGRITY,
			MODEL_CHECKED,
			ALLOW_RUN,
			ALLOW_WARNINGS,
			DENY_WARNINGS,
			NO_RED_ZONE,
			NO_STARTUP_CODE,
			O0,
			O1,
			O2,
			O3,
			OBJECT_FORMAT,
			OS,
			OUTPUT,
			PACKAGE_PATH,
			RELOCATION_MODEL,
			SETTING,
			OVERLAY,
			DIAGNOSTICS,
			INDEX,
			TARGETS,
			SHOW_INSERTED,
			STACK_CHECK,
			STOP_BEFORE_ASSEMBLY,
			STOP_BEFORE_LOWERING,
			STOP_BEFORE_LINK,
			CHECK,
			SUBARCHITECTURE,
			VALGRIND_SECRETS,
			TIME_PHASES,
			NO_DOCUMENTATION_CHECKS,
			TEST,
			TEST_FILTER,
			TEST_TAGS,
			TEST_SEED,
			TEST_RUNS,
			FUZZ,
			FUZZ_SECONDS,
			FUZZ_RUNS,
			FUZZ_FOLDER,
			FUZZ_SEED,
			VENDOR,
			VERSION,
		};

		struct OptionMapping {
			const char* name;
			const size_t name_length;
			const Option option;

			constexpr OptionMapping(const char* name, const Option option)
				: name{ name }
				, name_length{ constexpr_strlen(name) }
				, option{ option }
			{}
			OptionMapping(const OptionMapping&) = delete;
			OptionMapping& operator=(const OptionMapping&) = delete;
			OptionMapping& operator=(OptionMapping&&) = delete;
			constexpr ~OptionMapping() = default;
		};

		struct OptionDescription {
			const char* summary;
			const Option option;
			const bool has_args;
			const bool multiple_args;
			const char _padding[2] = { 0 };

			constexpr OptionDescription(const Option option,
				const char* summary,
				const bool has_args,
				const bool multiple_args = false)
				: summary{ summary }
				, option{ option }
				, has_args{ has_args }
				, multiple_args{ multiple_args }
			{}
			OptionDescription(const OptionDescription&) = delete;
			OptionDescription& operator=(const OptionDescription&) = delete;
			OptionDescription& operator=(OptionDescription&&) = delete;
			constexpr ~OptionDescription() = default;
		};

		static constexpr bool NO_ARGS = false;
		static constexpr bool HAS_ARGS = true;
		static constexpr bool MULTIPLE_ARGS = true;

		//NOTE(ches) these are in the order that we'll print them out in
		static constexpr OptionMapping OPTION_MAPPINGS[] = {
			{"-s", Option::STOP_BEFORE_LOWERING},
			{"--stop-before-lowering", Option::STOP_BEFORE_LOWERING},
			{"-S", Option::STOP_BEFORE_ASSEMBLY},
			{"--stop-before-assembly", Option::STOP_BEFORE_ASSEMBLY},
			{"-c", Option::STOP_BEFORE_LINK},
			{"--stop-before-link", Option::STOP_BEFORE_LINK},
			{"--check", Option::CHECK},
			{"-o", Option::OUTPUT},
			{"--output", Option::OUTPUT},
			{"-O0", Option::O0},
			{"-O1", Option::O1},
			{"-O2", Option::O2},
			{"-O3", Option::O3},
			{"--help", Option::HELP},
			{"--list", Option::LIST},
			{"--version", Option::VERSION},
			{"-d", Option::DEBUG_INFO},
			{"--debug", Option::DEBUG_INFO},
			{"--generate-all", Option::GENERATE_ALL},
			{"--architecture", Option::ARCHITECTURE},
			{"--arch", Option::ARCHITECTURE},
			{"--subarchitecture", Option::SUBARCHITECTURE},
			{"--subarch", Option::SUBARCHITECTURE},
			{"--vendor", Option::VENDOR},
			{"--os", Option::OS},
			{"--environment", Option::ENVIRONMENT},
			{"--env", Option::ENVIRONMENT},
			{"-mcpu", Option::CPU},
			{"--cpu", Option::CPU},
			{"--cpu-features", Option::CPU_FEATURES},
			{"--object-format", Option::OBJECT_FORMAT},
			{"--obj", Option::OBJECT_FORMAT},
			{"--code-model", Option::CODE_MODEL},
			{"--relocation-model", Option::RELOCATION_MODEL},
			{"--no-red-zone", Option::NO_RED_ZONE},
			{"--address-zero-is-memory", Option::ADDRESS_ZERO_IS_MEMORY},
			{"--control-flow-integrity", Option::CONTROL_FLOW_INTEGRITY},
			{"--model-checked", Option::MODEL_CHECKED},
			{"--entry", Option::ENTRY},
			{"--no-startup-code", Option::NO_STARTUP_CODE},
			{"--linker-script", Option::LINKER_SCRIPT},
			{"--sysroot", Option::SYSROOT},
			{"--library-path", Option::LIBRARY_PATH},
			{"--stack-check", Option::STACK_CHECK},
			{"--install-path", Option::INSTALL_PATH},
			{"--package", Option::PACKAGE_PATH},
			{"--allow-run", Option::ALLOW_RUN},
			{"--allow", Option::ALLOW_WARNINGS},
			{"--deny", Option::DENY_WARNINGS},
			{"--valgrind-secrets", Option::VALGRIND_SECRETS},
			{"--time-phases", Option::TIME_PHASES},
			{"--no-documentation-checks", Option::NO_DOCUMENTATION_CHECKS},
			{"--jobs", Option::JOBS},
			{"--cache", Option::CACHE},
			{"--no-cache", Option::NO_CACHE},
			{"--setting", Option::SETTING},
			{"--overlay", Option::OVERLAY},
			{"--diagnostics", Option::DIAGNOSTICS},
			{"--index", Option::INDEX},
			{"--targets", Option::TARGETS},
			{"--show-inserted", Option::SHOW_INSERTED},
			{"--test", Option::TEST},
			{"--test-filter", Option::TEST_FILTER},
			{"--test-tags", Option::TEST_TAGS},
			{"--test-seed", Option::TEST_SEED},
			{"--test-runs", Option::TEST_RUNS},
			{"--fuzz", Option::FUZZ},
			{"--fuzz-seconds", Option::FUZZ_SECONDS},
			{"--fuzz-runs", Option::FUZZ_RUNS},
			{"--fuzz-folder", Option::FUZZ_FOLDER},
			{"--fuzz-seed", Option::FUZZ_SEED},
		};

		//NOTE(ches) these are in the order that we'll print them out in
		static constexpr OptionDescription NAMED_OPTIONS[] = {
			{Option::STOP_BEFORE_LOWERING, "Stop after compiling, do not lower MLIR to LLVM IR", NO_ARGS},
			{Option::STOP_BEFORE_ASSEMBLY, "Stop after lowering to LLVM IR, do not assemble", NO_ARGS},
			{Option::STOP_BEFORE_LINK, "Compile or assemble sources, but do not link", NO_ARGS},
			{Option::CHECK, "Check the program and run its compile-time code, writing nothing: for a build package, each target, without the build's steps", NO_ARGS},
			{Option::OUTPUT, "Place output in the specified file", HAS_ARGS},
			{Option::HELP, "Print out a help message", NO_ARGS},
			{Option::LIST, "List the names a target flag takes: architecture (arch), subarchitecture (subarch), vendor, os, environment (env) or object-format (obj)", HAS_ARGS, MULTIPLE_ARGS},
			{Option::VERSION, "Print version information", NO_ARGS},
			{Option::O0, "Disable as many optimizations as possible", NO_ARGS},
			{Option::O1, "Optimize quickly without destroying debuggability", NO_ARGS},
			{Option::O2, "Optimize for fast execution as much as possible without slowdown, the default", NO_ARGS},
			{Option::O3, "Optimize for fast execution as much as possible", NO_ARGS},
			{Option::DEBUG_INFO, "Produce debug information", NO_ARGS},
			{Option::GENERATE_ALL, "Generate every function the packages declare, used or not", NO_ARGS},
			{Option::VALGRIND_SECRETS, "Tell Valgrind's Memcheck secrets are undefined, so it reports branches and addresses that depend on them", NO_ARGS},
			{Option::TIME_PHASES, "Print how long each phase of compiling took, on standard error", NO_ARGS},
			{Option::NO_DOCUMENTATION_CHECKS, "Don't report malformed documentation comments, or ones that don't match what they document", NO_ARGS},
			{Option::TEST, "Build a program that runs the package's #test functions and reports them, in place of its entry (docs/testing.md)", NO_ARGS},
			{Option::TEST_FILTER, "With --test, run only the tests whose names contain this text", HAS_ARGS},
			{Option::TEST_TAGS, "With --test, which tags' tests run, like +slow,-network: +tag adds a tag left out by default, -tag leaves one out, all adds every tag, and a bare tag runs only its tests", HAS_ARGS},
			{Option::TEST_SEED, "With --test, the seed property tests draw their cases from, a number; without it each test has its own, the same in every run", HAS_ARGS},
			{Option::TEST_RUNS, "With --test, how many cases each property test draws, 100 by default", HAS_ARGS},
			{Option::FUZZ, "Build a program that fuzzes the package's property test of this name, with coverage, in place of its entry (docs/testing.md)", HAS_ARGS},
			{Option::FUZZ_SECONDS, "With --fuzz, how long the program fuzzes, in seconds: 60 by default, 0 for no limit", HAS_ARGS},
			{Option::FUZZ_RUNS, "With --fuzz, how many inputs the program tries at most: no limit by default", HAS_ARGS},
			{Option::FUZZ_FOLDER, "With --fuzz, where the program keeps its corpus and what it finds: fuzz/<test> by default, from where it runs", HAS_ARGS},
			{Option::FUZZ_SEED, "With --fuzz, the seed the program's changes to inputs come from, a number, so a run can be repeated: from the clock by default", HAS_ARGS},
			{Option::JOBS, "How many of a build package's targets are built at once: 1 for one at a time, 0 (the default) for as many as suit the machine", HAS_ARGS},
			{Option::CACHE, "The folder the build cache keeps programs' outputs in, to reuse when one is built the same again: the user's cache folder by default", HAS_ARGS},
			{Option::NO_CACHE, "Build every program afresh, neither reusing nor keeping outputs in the build cache", NO_ARGS},
			{Option::ARCHITECTURE, "Specify the target architecture", HAS_ARGS},
			{Option::SUBARCHITECTURE, "Specify the target subarchitecture", HAS_ARGS},
			{Option::VENDOR, "Specify the target vendor", HAS_ARGS},
			{Option::OS, "Specify the target OS", HAS_ARGS},
			{Option::ENVIRONMENT, "Specify the target environment", HAS_ARGS},
			{Option::CPU, "The CPU to target, defaults to 'generic'", HAS_ARGS},
			{Option::CPU_FEATURES, "The CPU features to target, defaults to blank", HAS_ARGS},
			{Option::OBJECT_FORMAT, "Specify the intermediary object format, which follows the OS by default", HAS_ARGS},
			{Option::CODE_MODEL, "How far apart code and data may be: default, small, kernel, medium or large", HAS_ARGS},
			{Option::RELOCATION_MODEL, "Absolute or position-independent addresses: static or pic, the default", HAS_ARGS},
			{Option::NO_RED_ZONE, "Don't use the area below the stack pointer, for kernel code", NO_ARGS},
			{Option::ADDRESS_ZERO_IS_MEMORY, "Address 0 is memory on this target, so accesses to it through a rawptr are kept", NO_ARGS},
			{Option::CONTROL_FLOW_INTEGRITY, "Hardware control-flow integrity: landing pads, signed returns, and shadow stacks' notes", NO_ARGS},
			{Option::MODEL_CHECKED, "Atomics, fences and spin hints call the model checker's hooks, for model-checked tests", NO_ARGS},
			{Option::ENTRY, "The function the program starts at, defaults to main", HAS_ARGS},
			{Option::NO_STARTUP_CODE, "Leave out the startup code, for freestanding programs whose entry sets up a carrier and context itself", NO_ARGS},
			{Option::LINKER_SCRIPT, "Linker script that places sections, for outputs loaded at fixed addresses", HAS_ARGS},
			{Option::SYSROOT, "Folder with the target's shared libraries, for a Linux program that links C or a macOS program", HAS_ARGS},
			{Option::LIBRARY_PATH, "Folders the linker looks in for #library's libraries, before its own", HAS_ARGS, MULTIPLE_ARGS},
			{Option::STACK_CHECK, "What a function does without room on the stack: off, the default, or trap, which needs a carrier block", HAS_ARGS},
			{Option::INSTALL_PATH, "Folder containing the standard libraries", HAS_ARGS},
			{Option::PACKAGE_PATH, "Paths to builtin package(s), written as \"package:path\"", HAS_ARGS, MULTIPLE_ARGS},
			{Option::SETTING, "Settings compile-time code reads with compiler.target_setting, written as \"name=value\"", HAS_ARGS, MULTIPLE_ARGS},
			{Option::OVERLAY, "Files read in place of others, like an editor's unsaved buffers, written as \"path=file\"", HAS_ARGS, MULTIPLE_ARGS},
			{Option::DIAGNOSTICS, "How diagnostics are printed: text, the default, or json, one object a line on standard output with everything else on standard error", HAS_ARGS},
			{Option::INDEX, "Where to write the name index, what each name refers to, for an editor (docs/compilation.md)", HAS_ARGS},
			{Option::TARGETS, "Of a build package's targets, only these, by name, without the build's steps", HAS_ARGS, MULTIPLE_ARGS},
			{Option::ALLOW_WARNINGS, "Warnings not to show, separated by commas: a prefix:code like hemera:W2001, a prefix's every warning like fonts:*, or * for all", HAS_ARGS, MULTIPLE_ARGS},
			{Option::DENY_WARNINGS, "Warnings to make errors, written as --allow's, like * so a build has none", HAS_ARGS, MULTIPLE_ARGS},
			{Option::ALLOW_RUN, "Let the build package's compile-time code run programs and write outside the output folder", NO_ARGS},
			{Option::SHOW_INSERTED, "Print the code #insert puts at a place, written as \"file:line\", for reading what was made", HAS_ARGS, MULTIPLE_ARGS},
		};

		struct OptionWithValue {
			Option option;
			const char padding[4] = { 0 };
			MyVector<MyString> values;

			OptionWithValue() = default;
			OptionWithValue(const OptionWithValue&) = delete;
			OptionWithValue(OptionWithValue&&) = default;
			OptionWithValue& operator=(const OptionWithValue&) = delete;
			OptionWithValue& operator=(OptionWithValue&&) = delete;
		};

		struct UnprocessedOptions {
			MyVector<Option> options;
			MyVector<OptionWithValue> options_with_values;
			MyString input;

			UnprocessedOptions(Allocator<>& allocator);
			UnprocessedOptions(const UnprocessedOptions&) = delete;
			UnprocessedOptions(UnprocessedOptions&&) = delete;
			UnprocessedOptions& operator=(const UnprocessedOptions&) = delete;
			UnprocessedOptions& operator=(UnprocessedOptions&&) = delete;
		};
		
		bool parse_arguments(int argc, char* argv[], UnprocessedOptions& output,
			Allocator<> alloc);

		std::optional<const OptionDescription*> find_option(const char* option);
	}
	
}
