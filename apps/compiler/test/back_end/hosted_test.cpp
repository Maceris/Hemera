#include <cstdlib>
#include <filesystem>
#include <format>
#include <fstream>
#include <iterator>
#include <map>
#include <memory>
#include <sstream>
#include <string>

#include "gtest/gtest.h"

#include "back_end/back_end.h"
#include "back_end/check_interface.h"
#include "back_end/symbolize.h"
#include "cmd_line/options.h"
#include "error/reporting.h"
#include "front_end/front_end.h"
#include "front_end/info.h"
#include "front_end/name_index.h"
#include "hmir/hmir_dialect.h"
#include "middle_end/build.h"
#include "middle_end/generate.h"
#include "llvm/Support/JSON.h"
#include "middle_end/reflection.h"
#include "../string_cache_guard.h"

#include "llvm/IR/InstrTypes.h"
#include "llvm/IR/IntrinsicInst.h"
#include "llvm/IR/LLVMContext.h"
#include "llvm/IR/Module.h"
#include "llvm/Object/COFFImportFile.h"
#include "llvm/Support/Program.h"
#include "mlir/IR/BuiltinDialect.h"

static std::filesystem::path scenario(std::string_view name) {
	return std::filesystem::path(__FILE__).remove_filename() / "scenarios" / name;
}

// std, in the repository: apps/compiler/test/back_end/hosted_test.cpp
static std::filesystem::path std_folder() {
	return std::filesystem::path(__FILE__).parent_path().parent_path().parent_path().parent_path().parent_path() / "std";
}

// A file's bytes, or nothing if it can't be read.
static std::string read_file(const std::filesystem::path& path) {
	std::ifstream file(path, std::ios::binary);
	return std::string(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>());
}

// What a hosted program wrote, to standard output and to standard error, and where the program is.
struct HostedOutput {
	std::string output;
	std::string error;
	std::string executable;
};

/*
 * A hosted program, compiled the whole way: generated, lowered, assembled, linked with lld-link,
 * then run, with what it writes to standard output and error kept in files. Its main returns 42
 * if everything it checks worked, or the number of the first check that failed.
 */
static HostedOutput run_hosted(std::string_view name, hemera::TargetStackCheck stack_check, int expected_exit_code = 42,
	std::string_view arguments = "", bool debug_info = false, bool generate_all = false, bool valgrind_secrets = false,
	const std::vector<std::filesystem::path>& library_paths = {}, bool test = false, std::string_view test_filter = "",
	std::string_view fuzz = "", bool model_checked = false, std::string_view cpu = "", bool unoptimized = false)
{
	HostedOutput result;
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;

	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "hosted");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	// In the build folder, which antivirus software is likelier to leave alone than the temp folder
	const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR)
		/ (cpu.empty() ? std::string(name) : std::format("{}_{}", name, cpu));
	std::filesystem::create_directories(output_folder);
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario(name));
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.output_name = (output_folder / name).string();
	options.stack_check = stack_check;
	options.model_checked = model_checked;
	options.cpu = cpu;
	options.debug_info = debug_info;
	if (unoptimized) {
		options.optimization_level = hemera::OptimizationLevel::O0;
	}
	options.generate_all = generate_all;
	options.valgrind_secrets = valgrind_secrets;
	options.library_paths = library_paths;
	// hemera --test: the package's #test functions run in place of its entry (docs/testing.md)
	if (test) {
		options.test = true;
		options.entry = std::string(hemera::TEST_ENTRY);
		options.test_filter = test_filter;
	}
	/*
	 * hemera --fuzz: the one test fuzzed from a fixed seed, a few seconds at most, its folder made afresh beside the
	 * program, so a run finds what it finds the same way every time
	 */
	if (!fuzz.empty()) {
		options.test = true;
		options.entry = std::string(hemera::TEST_ENTRY);
		options.fuzz = fuzz;
		options.fuzz_seed = 1;
		options.fuzz_seconds = 60;
		options.fuzz_runs = 2'000'000;
		const std::filesystem::path folder = output_folder / "fuzz";
		std::filesystem::remove_all(folder);
		options.fuzz_folder = folder.generic_string();
	}
	const std::string object_file = std::format("{}.o", options.output_name);
	const std::string executable = std::format("{}.exe", options.output_name);
	result.executable = executable;
	std::filesystem::remove(executable);

	hemera::kick_off_processing(program_info.get(), &options);
	EXPECT_EQ(hemera::error_count(), 0) << "first error: " << static_cast<int>(hemera::error_list()->front());
	if (hemera::error_count() != 0 || !hemera::generate_program(program_info.get(), options, module)) {
		ADD_FAILURE() << "generating failed";
		return result;
	}

	llvm::LLVMContext llvm_context;
	std::unique_ptr<llvm::Module> lowered = hemera::lower_to_llvm(module, llvm_context, options);
	if (lowered == nullptr) {
		ADD_FAILURE() << "lowering failed";
		return result;
	}

	hemera::BackendLLVM backend;
	EXPECT_TRUE(backend.initialize(options));
	EXPECT_TRUE(backend.generate_object_file(options, *lowered, object_file));
	backend.link(options, object_file);
	backend.destroy();
	EXPECT_EQ(hemera::error_count(), 0);
	if (!std::filesystem::exists(executable)) {
		ADD_FAILURE() << "linking failed";
		return result;
	}

	// On Windows, system gives the program's exit code; cmd takes off the outermost quotes
	const std::filesystem::path output_file = output_folder / "output.txt";
	const std::filesystem::path error_file = output_folder / "error.txt";
	EXPECT_EQ(std::system(std::format("\"\"{}\" {} > \"{}\" 2> \"{}\"\"", executable, arguments, output_file.string(), error_file.string()).c_str()),
		expected_exit_code);
	result.output = read_file(output_file);
	result.error = read_file(error_file);

	module.erase();
	return result;
}

TEST(Hosted, RunsProgram)
{
	run_hosted("hosted", hemera::TargetStackCheck::Off);
}

/*
 * A package built from the folder its sources are in, to output_name, for Windows or Linux, with or without debug info,
 * without running it: whether it built.
 */
static bool build_from(const std::filesystem::path& sources, const std::filesystem::path& output_name, bool linux, bool debug_info)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;
	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "copied");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	std::filesystem::create_directories(output_name.parent_path());
	hemera::Options options;
	options.input = std::filesystem::canonical(sources);
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.output_name = output_name.string();
	options.stack_check = hemera::TargetStackCheck::Off;
	options.debug_info = debug_info;
	if (linux) {
		options.os = hemera::OSType::Linux;
		options.object_format = hemera::ObjectFormatType::ELF;
		options.vendor = hemera::VendorType::UnknownVendor;
		options.environment = hemera::EnvironmentType::GNU;
	}
	const std::string object_file = std::format("{}.o", options.output_name);
	hemera::kick_off_processing(program_info.get(), &options);
	if (hemera::error_count() != 0 || !hemera::generate_program(program_info.get(), options, module)) {
		return false;
	}
	llvm::LLVMContext llvm_context;
	std::unique_ptr<llvm::Module> lowered = hemera::lower_to_llvm(module, llvm_context, options);
	if (lowered == nullptr) {
		return false;
	}
	hemera::BackendLLVM backend;
	const bool built = backend.initialize(options) && backend.generate_object_file(options, *lowered, object_file);
	if (built) {
		backend.link(options, object_file);
	}
	backend.destroy();
	module.erase();
	return built && hemera::error_count() == 0;
}

/*
 * Compile-time code for a macOS program, compiled here: base's code for macOS calls libSystem, which this host doesn't
 * have, so its foreign functions are stand-ins that stop if they're run, and the constant that reaches them is still
 * worked out. Only the object file is made, which needs no SDK.
 */
TEST(Hosted, WorksOutConstantsForAnotherSystem)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;
	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "elsewhere");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	const std::filesystem::path output = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "compile_time_elsewhere";
	std::filesystem::create_directories(output);
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("compile_time_elsewhere"));
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.output_name = (output / "program").string();
	options.architecture = hemera::ArchType::aarch64;
	options.vendor = hemera::VendorType::Apple;
	options.os = hemera::OSType::MacOSX;
	options.environment = hemera::EnvironmentType::UnknownEnvironment;
	options.object_format = hemera::ObjectFormatType::MachO;
	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0u);
	ASSERT_TRUE(hemera::generate_program(program_info.get(), options, module));
	llvm::LLVMContext llvm_context;
	std::unique_ptr<llvm::Module> lowered = hemera::lower_to_llvm(module, llvm_context, options);
	ASSERT_NE(lowered, nullptr);
	hemera::BackendLLVM backend;
	ASSERT_TRUE(backend.initialize(options));
	EXPECT_TRUE(backend.generate_object_file(options, *lowered, (output / "program.o").string()));
	backend.destroy();
	module.erase();
	EXPECT_EQ(hemera::error_count(), 0u);
}

/*
 * docs/compilation.md, Linking: with nothing on the PATH, a program for Windows and one for Linux are linked by the
 * lld-link and ld.lld beside the compiler, which its build puts there with the DLLs they load; the tests run from the
 * same folder.
 */
TEST(Hosted, LinksWithTheLinkerBesideTheCompiler)
{
	const char* kept = std::getenv("PATH");
	const std::string path = kept != nullptr ? kept : "";
	const std::filesystem::path empty = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "linker_beside" / "empty";
	std::filesystem::create_directories(empty);
	ASSERT_EQ(_putenv_s("PATH", empty.string().c_str()), 0);
	const std::filesystem::path output = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "linker_beside";
	std::filesystem::remove(output / "windows.exe");
	std::filesystem::remove(output / "linux");
	const bool windows = build_from(scenario("assertion"), output / "windows", false, false);
	const bool linux = build_from(scenario("assertion"), output / "linux", true, false);
	ASSERT_EQ(_putenv_s("PATH", path.c_str()), 0);
	EXPECT_TRUE(windows);
	EXPECT_TRUE(linux);
	EXPECT_TRUE(std::filesystem::exists(output / "windows.exe"));
	EXPECT_TRUE(std::filesystem::exists(output / "linux"));
}

/*
 * docs/compilation.md, Deterministic Output: one package's sources in two folders, at different depths, built to the
 * same output path for Windows and for Linux, with and without debug info, give the same bytes, PDB and all. Its
 * #caller_location and debug info name its files relative to it, and base's and std's as <base>/... and <std>/....
 */
TEST(Hosted, BuildsTheSameWhereverTheSourcesAre)
{
	const std::filesystem::path root = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "sources_anywhere";
	std::filesystem::remove_all(root);
	const std::filesystem::path first = root / "first" / "assertion";
	const std::filesystem::path second = root / "second" / "deeper" / "assertion";
	for (const std::filesystem::path& copy : { first, second }) {
		std::filesystem::create_directories(copy);
		std::filesystem::copy(scenario("assertion"), copy, std::filesystem::copy_options::recursive);
	}
	for (const bool linux : { false, true }) {
		for (const bool debug_info : { false, true }) {
			const std::filesystem::path output = root / "out" / "program";
			const std::filesystem::path program = linux ? output : std::filesystem::path(output.string() + ".exe");
			const std::filesystem::path pdb = std::filesystem::path(output.string() + ".pdb");
			ASSERT_TRUE(build_from(first, output, linux, debug_info));
			const std::string built = read_file(program);
			const std::string debug = !linux && debug_info ? read_file(pdb) : std::string();
			ASSERT_FALSE(built.empty());
			ASSERT_TRUE(build_from(second, output, linux, debug_info));
			EXPECT_TRUE(read_file(program) == built) << (linux ? "Linux" : "Windows") << (debug_info ? ", debug info" : "");
			if (!linux && debug_info) {
				EXPECT_TRUE(read_file(pdb) == debug) << "the PDB differs";
			}
			// Nothing in it says where the sources were
			EXPECT_EQ(built.find("sources_anywhere"), std::string::npos) << (linux ? "Linux" : "Windows") << (debug_info ? ", debug info" : "");
		}
	}
}

/*
 * A program large enough to be generated in parts, with debug info, built twice the same way: the program and
 * its PDB are the same bytes each time, with no link time in them (docs/compilation.md, Generating in Parallel).
 */
TEST(Hosted, BuildsTheSameEveryTime)
{
	const HostedOutput first = run_hosted("curves", hemera::TargetStackCheck::Off, 0, "", true, false, false, {}, true);
	const std::filesystem::path pdb = std::filesystem::path(first.executable).replace_extension(".pdb");
	const std::string program = read_file(first.executable);
	const std::string debug_info = read_file(pdb);
	ASSERT_FALSE(program.empty());
	ASSERT_FALSE(debug_info.empty());
	const HostedOutput second = run_hosted("curves", hemera::TargetStackCheck::Off, 0, "", true, false, false, {}, true);
	EXPECT_TRUE(read_file(second.executable) == program) << "the program differs from the first build";
	EXPECT_TRUE(read_file(pdb) == debug_info) << "its PDB differs from the first build";
}

// Results and parameters too large for registers, through pointers (docs/calling_convention.md, Large Values).
TEST(Hosted, PassesLargeValues)
{
	run_hosted("large_values", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// An object file in a folder that isn't there is reported (E6000), rather than written to a stream that never opened.
TEST(Hosted, ReportsUnwritableOutput)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;
	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "hosted");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	const std::filesystem::path missing = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "no_such_folder" / "deeper";
	std::filesystem::remove_all(missing.parent_path());
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("hosted"));
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.output_name = (missing / "hosted").string();
	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0);
	ASSERT_TRUE(hemera::generate_program(program_info.get(), options, module));
	llvm::LLVMContext llvm_context;
	std::unique_ptr<llvm::Module> lowered = hemera::lower_to_llvm(module, llvm_context, options);
	ASSERT_NE(lowered, nullptr);

	hemera::BackendLLVM backend;
	ASSERT_TRUE(backend.initialize(options));
	EXPECT_FALSE(backend.generate_object_file(options, *lowered, std::format("{}.o", options.output_name)));
	backend.destroy();
	ASSERT_EQ(hemera::error_count(), 1);
	EXPECT_EQ(hemera::error_list()->front(), hemera::ErrorCode::E6000);
	module.erase();
}

/*
 * Fibers taking turns in a std/fiber pool with one carrier, one of them growing its stack onto segments:
 * on Windows, Hemera's frames chain through rbp like elsewhere (docs/calling_convention.md, Windows x64).
 */
TEST(Hosted, RunsFibers)
{
	run_hosted("fibers", hemera::TargetStackCheck::Morestack, 0, "", false, false, false, {}, true);
}

/*
 * Threads on Windows, each with its own carrier block: a plain main thread, two threads sharing
 * one std/fiber pool and three sharing another, and a thread without a pool. Built with morestack,
 * so stacks grow onto segments allocated as they're needed.
 */
TEST(Hosted, RunsThreads)
{
	run_hosted("threads", hemera::TargetStackCheck::Morestack, 0, "", false, false, false, {}, true);
}

/*
 * #foreign functions taking a cstring, optional pointers and a function value C calls back, each one register as C
 * sees them (docs/directives.md, #foreign).
 */
TEST(Hosted, PassesPointersToForeignFunctions)
{
	run_hosted("foreign_pointers", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std/window on Windows: a hidden window opens at the size asked for and closes; messages posted and sent to it, which
 * user32 hands to its window procedure, a Hemera function C calls back, come back as its events, in order; pixels
 * presented to it, shown below every other window, read back through GDI; events the program posts come back among
 * the system's, and a simulated pointer in the context finds the program's hidden windows.
 */
TEST(Hosted, OpensWindows)
{
	const HostedOutput checked = run_hosted("window", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("19 tests: 19 passed, 0 failed"), std::string::npos) << checked.output;
}

/*
 * std/window's newer input on Windows: left and right modifiers, the keypad and punctuation from posted messages,
 * Print Screen's key-up given its key-down, the horizontal wheel, the pointer leaving, Shift and Windows keys given
 * the key-ups Windows misses, and the pointer's shape and position.
 */
TEST(Hosted, ReadsWindowInput)
{
	const HostedOutput checked = run_hosted("window_input", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("3 tests: 3 passed, 0 failed"), std::string::npos) << checked.output;
}

/*
 * std/gamepad: pads that are made up, dead zones, XInput's states as State, and XInput found and asked, whether or not
 * there's a pad.
 */
TEST(Hosted, ReadsGamepads)
{
	const HostedOutput checked = run_hosted("gamepad", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("9 tests: 9 passed, 0 failed"), std::string::npos) << checked.output;
}

/*
 * std/window's clipboard on Windows: text put there comes back, whatever its characters, and what other programs put
 * there is read, all on a clipboard of the test's own rather than the user's.
 */
TEST(Hosted, CopiesAndPastesText)
{
	const HostedOutput checked = run_hosted("window_clipboard", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	// Skipped where the process may not open a clipboard, so only a failure is one
	EXPECT_NE(checked.output.find("0 failed"), std::string::npos) << checked.output;
}

/*
 * 128-bit integers divided and converted to and from floats, which no processor has instructions for, their constants,
 * and written as text (base/runtime/wide.hsc), optimized and not.
 */
TEST(Hosted, WorksWithWideIntegers)
{
	const HostedOutput checked = run_hosted("wide_integers", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("5 tests: 5 passed, 0 failed"), std::string::npos) << checked.output;
	const HostedOutput plain = run_hosted("wide_integers", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true, "", "", false, "", true);
	EXPECT_NE(plain.output.find("5 tests: 5 passed, 0 failed"), std::string::npos) << plain.output;
}

/*
 * #foreign functions marked #variadic_after, called with C's variadic arguments in registers and on the stack
 * (docs/directives.md, #variadic_after).
 */
TEST(Hosted, PassesVariadicArgumentsToForeignFunctions)
{
	run_hosted("foreign_variadic", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * #foreign functions taking and giving structs by value, from C built by the C compiler the tests are, into a static
 * library (HEMERA_TEST_C_LIBRARIES): in integer registers, floating-point ones and both, through pointers to copies,
 * written where the caller says, and on the stack once the registers are used (docs/directives.md, #foreign). Built
 * unoptimized too, where the calls aren't folded into their callers.
 */
TEST(Hosted, PassesStructsByValueToForeignFunctions)
{
	const std::vector<std::filesystem::path> libraries{ HEMERA_TEST_C_LIBRARIES };
	run_hosted("foreign_struct_by_value", hemera::TargetStackCheck::Off, 42, "", false, false, false, libraries);
	run_hosted("foreign_struct_by_value", hemera::TargetStackCheck::Morestack, 42, "", true, false, false, libraries, false, "", "",
		false, "", true);
}

// The hosted context's allocator, from several threads at once.
TEST(Hosted, AllocatesFromThreads)
{
	run_hosted("heap", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/containers, which need no allocator.
TEST(Hosted, UsesContainers)
{
	run_hosted("containers", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/slices: sorts, stable and not, in place and through scratch, on fixed, patterned and drawn values; std/slices/allocating;
// searches against a scan; the whole-view functions.
TEST(Hosted, SortsAndSearchesSlices)
{
	run_hosted("slices", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/random's generators: published outputs, repeatable seeds, their ranges, shuffle and choice.
TEST(Hosted, DrawsFromSeededGenerators)
{
	run_hosted("random_generators", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/encoding/binary: numbers at offsets in either byte order, nothing past the end, and Reader and Writer
TEST(Hosted, ReadsAndWritesBytes)
{
	run_hosted("binary", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std/strings: finding from the end, trimming, comparing, lines and fields, the strings join and replace make, and
 * the Builder
 */
TEST(Hosted, WorksWithStrings)
{
	run_hosted("strings", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/math's whole-number helpers: gcd, lcm, powers, saturating and checked arithmetic, lerp and round
TEST(Hosted, WorksWithNumbers)
{
	run_hosted("math_numbers", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std/encoding's base64 and hex: RFC 4648's vectors, the URL alphabet, unpadded text, and what decoding refuses; and
 * JSON: every kind read, escapes and surrogate pairs, exact integers, each error and where, nesting limits, compact and
 * indented writing, a writer's misuse, and each allocation failing in turn
 */
TEST(Hosted, EncodesBase64HexAndJson)
{
	run_hosted("encoding", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std/encoding/kdl: every one of the KDL project's test cases, at run time and at compile time, where each node, argument
 * and property is, each error and where, exact numbers, nesting limits, each allocation failing in turn, and properties
 * of any text at all
 */
TEST(Hosted, ReadsAndWritesKdl)
{
	run_hosted("kdl", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std/encoding/png and std/encoding/zlib: every colour type and depth from files Python's zlib packed, each cut short and
 * with each byte changed, limits, and anything written read back
 */
TEST(Hosted, ReadsAndWritesPng)
{
	run_hosted("png", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/hashing: CRC-32, Adler-32, FNV-1a and wyhash against their published and reference values, and hash_combine
TEST(Hosted, HashesWithFnvAndWyhash)
{
	run_hosted("hashing", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std/memory/mmio over ordinary memory standing in for a register block: each width, both byte orders, 64-bit
 * registers as halves, bits set, cleared and changed, and waiting for bits a bounded number of reads
 */
TEST(Hosted, AccessesRegistersWithMmio)
{
	run_hosted("mmio", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std/time's durations, stopwatch and RFC 3339: durations made, counted, compared, written and read back as Go writes
 * them; a stopwatch on a clock the test moves; RFC 3339 in UTC and offsets, read back, and what's refused
 */
TEST(Hosted, WritesAndReadsTimeText)
{
	run_hosted("time_text", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std/containers/growable: a priority queue in its orders, taken from the middle and sorting many; a deque from both
 * ends across its growing; a bit set grown, searched and cleared; and each try_ form when the allocator fails
 */
TEST(Hosted, GrowsQueuesDequesAndBitSets)
{
	run_hosted("growable", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std/concurrency between threads: a wait group counting them out, a semaphore never letting in more than its
 * permits, a read-write lock never showing a write half done, a Once running its action once; and each try_ form,
 * a Channel's among them
 */
TEST(Hosted, CoordinatesThreads)
{
	run_hosted("coordination", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Format string options, in base's output_format and std's text_buffer (docs/format_strings.md).
TEST(Hosted, FormatsWithOptions)
{
	run_hosted("format", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// using on named fields: through pointers, and structs held in place (docs/types.md, Structs).
TEST(Hosted, UsesThroughFields)
{
	run_hosted("using_fields", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Generic arguments given with mut, and instances given mut becoming read-only (docs/types.md, Mutability).
TEST(Hosted, GivesMutToGenerics)
{
	run_hosted("mut_arguments", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Owned types: released, moved, taken, shared, in arrays and matches (docs/memory.md, Owned Types).
TEST(Hosted, ReleasesOwners)
{
	run_hosted("owned", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/unicode: UTF-8, every case of the UCD's GraphemeBreakTest.txt, the columns clusters take, and normalization
// against NormalizationTest.txt, with case folding.
TEST(Hosted, SplitsGraphemeClusters)
{
	run_hosted("unicode", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/locale: numbers, dates and times as each locale writes them, and the locale in effect from the context.
TEST(Hosted, FormatsForLocales)
{
	run_hosted("locale", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * Two instances of a generic whose parameter is an optional of a generic alias, each with its own: the instances once
 * shared one about half the time, when an alias was keyed before it knew what it named, so it's built several times.
 */
TEST(Hosted, KeepsGenericAliasArgumentsApart)
{
	for (int build = 0; build < 8; ++build) {
		run_hosted("generic_alias_arguments", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	}
}

// Arguments and indexes in parentheses, and OS compared with an enum as a generic's argument.
TEST(Hosted, TakesParenthesizedArguments)
{
	run_hosted("parenthesized_arguments", hemera::TargetStackCheck::Off);
}

// #tags(...) and property tests: which tags a run leaves out, and failing cases shrunk to the smallest (docs/testing.md).
TEST(Hosted, RunsPropertyTestsAndTags)
{
	run_hosted("property_tests", hemera::TargetStackCheck::Off);
}

// A model-checked build (docs/testing.md, Model Checking): a lost update found with its schedule, atomic increments and a
// SpinLock that count right under every schedule, weak memory's relaxed message passing found, its released one not (both
// through the generic atomics, so those are modelled too), a compare-exchange that fails ordered by its failure ordering alone, and
// std's own: SharedPtr's counts and the fiber pool's carrier queues. Fibers grow their stacks in segments, as the checker's threads
// are fibers.
TEST(Hosted, ModelChecksAtomics)
{
	const HostedOutput checked = run_hosted("model_checking", hemera::TargetStackCheck::Morestack, 42, "", false, false, false, {}, false, "",
		"", true);
	EXPECT_NE(checked.output.find("found in execution"), std::string::npos) << checked.output;
	EXPECT_NE(checked.output.find("10 tests: 10 passed, 0 failed"), std::string::npos) << checked.output;
}

/*
 * base/intrinsics' float functions and bit counts: built for x86-64's first CPUs, without SSE4.1 and FMA, they round by
 * adding and fuse in software; for x86-64-v3, by instructions, and the software is held to them bit for bit.
 */
TEST(Hosted, RoundsAndFusesFloats)
{
	for (const std::string_view cpu : { "generic", "x86-64-v3" }) {
		const HostedOutput checked = run_hosted("float_intrinsics", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true,
			"", "", false, cpu);
		EXPECT_NE(checked.output.find("27 tests: 27 passed, 0 failed"), std::string::npos) << cpu << ": " << checked.output;
	}
}

// std/linear_algebra: vectors' functions, quaternions, determinants, inverses, and the transforms against where they put points.
TEST(Hosted, UsesLinearAlgebra)
{
	const HostedOutput checked = run_hosted("linear_algebra", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("6 tests: 6 passed, 0 failed"), std::string::npos) << checked.output;
}

// Matrices: literals row by row, stored column by column, the products, transpose, identity, casts and draws.
TEST(Hosted, ComputesWithMatrices)
{
	const HostedOutput checked = run_hosted("matrices", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("6 tests: 6 passed, 0 failed"), std::string::npos) << checked.output;
}

// Fixed arrays as vectors: element-wise arithmetic, at any length, and swizzles read and assigned through.
TEST(Hosted, DoesArithmeticOnArrays)
{
	const HostedOutput checked = run_hosted("array_arithmetic", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("6 tests: 6 passed, 0 failed"), std::string::npos) << checked.output;
}

/*
 * std/math: each function within its ulp bound of references worked out in far more precision (float_math's
 * make_references.py), special values, identities, and parsing correctly rounded, the slow path's halfway cases too;
 * f32's kernels and vectors' lanes; and std/math/fast within its bounds.
 */
TEST(Hosted, ComputesFloatMath)
{
	const HostedOutput checked = run_hosted("float_math", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("1333 tests: 1333 passed, 0 failed"), std::string::npos) << checked.output;
}

// std/tls: RFC 8448's Simple 1-RTT Handshake replayed as a client and as a server, and a client and a server in
// memory over each suite, Ed25519, a HelloRetryRequest, KeyUpdate and close_notify; chains refused for each reason, a
// changed record refused, a server without a chain refused, ALPN and exported keys, random bytes taken without harm,
// and a server's flight changed on its way never connecting.
TEST(Hosted, SpeaksTls)
{
	const HostedOutput checked = run_hosted("tls", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("11 tests: 11 passed, 0 failed"), std::string::npos) << checked.output;
}

// std/ntp: NTP's timestamps, offset and delay; NTS-KE's request and responses; and NTP with NTS against a server played
// in the test, its answers taken, or refused as forged, changed, for another request, a NAK or unsynchronized; and
// NTS-KE responses of any records read within their bounds.
TEST(Hosted, SpeaksNtpWithNts)
{
	const HostedOutput checked = run_hosted("ntp", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("6 tests: 6 passed, 0 failed"), std::string::npos) << checked.output;
}

// The network protocol's policies (std/os/slop_os/network): public addresses, what a policy allows, narrowing, and
// rules by name, which never reach an address that isn't public unless a range names it.
TEST(Hosted, ChecksNetworkPolicies)
{
	const HostedOutput checked = run_hosted("network_policy", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("9 tests: 9 passed, 0 failed"), std::string::npos) << checked.output;
}

// Fuzz targets run as property tests: the schema reader's, and one only fuzzing finds a failure in.
TEST(Hosted, RunsFuzzTargetsAsTests)
{
	run_hosted("fuzz_targets", hemera::TargetStackCheck::Off);
}

/*
 * hemera --fuzz: coverage guides the fuzzer to four bytes in a row, which inputs drawn at random would take billions
 * of tries to come on, and the input it reports is shrunk to just them.
 */
TEST(Hosted, FuzzesWithCoverage)
{
	const HostedOutput fuzzed = run_hosted("fuzz_targets", hemera::TargetStackCheck::Off, 1, "", false, false, false, {}, false, "",
		"finds_the_magic");
	EXPECT_NE(fuzzed.output.find("test finds_the_magic ... FAILED"), std::string::npos) << fuzzed.output;
	EXPECT_NE(fuzzed.output.find("note: drew [72, 69, 77, 82]"), std::string::npos) << fuzzed.output;
	EXPECT_NE(fuzzed.output.find("found by fuzzing"), std::string::npos) << fuzzed.output;
}

// #test(CASES): a test run once for each case of a constant array, each its own test (docs/testing.md).
TEST(Hosted, RunsTestsOverCases)
{
	run_hosted("test_cases", hemera::TargetStackCheck::Off);
}

// std/testing over Results that own what they hold, released once each, and a failure's text that's cut (docs/testing.md).
TEST(Hosted, TestsOwnedResults)
{
	run_hosted("testing_owned", hemera::TargetStackCheck::Off);
}

// std/testing: #test functions found through reflection, their assertions, and the runner's report (docs/testing.md).
TEST(Hosted, RunsTests)
{
	run_hosted("testing", hemera::TargetStackCheck::Off);
}

// hemera --test: the same package's tests run by the entry --test adds, reported to standard output, 1 when one failed.
TEST(Hosted, BuildsTestPrograms)
{
	const HostedOutput all = run_hosted("testing", hemera::TargetStackCheck::Off, 1, "", false, false, false, {}, true);
	EXPECT_NE(all.output.find("test reports_failures ... FAILED\n"), std::string::npos) << all.output;
	EXPECT_NE(all.output.find("        expected 13, got 12\n"), std::string::npos) << all.output;
	EXPECT_NE(all.output.find("4 tests: 1 passed, 2 failed, 1 skipped\n"), std::string::npos) << all.output;
	const HostedOutput filtered = run_hosted("testing", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true, "digits");
	EXPECT_EQ(filtered.output, "test parses_digits ... ok\n1 test: 1 passed, 0 failed, 3 filtered out\n");
}

// std/time_zones: TZif data parsed, and offsets from its transitions and its footer's POSIX TZ rule, north and south.
TEST(Hosted, ReadsTimeZones)
{
	run_hosted("time_zones", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/documentation.md: documentation comments read back at compile time, through reflection.
TEST(Hosted, ReadsDocumentation)
{
	run_hosted("documentation", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/regex: linear-time matching, leftmost-first, with captures, classes, anchors, repetition and errors.
TEST(Hosted, MatchesRegularExpressions)
{
	run_hosted("regex", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/memory's Arena: bumping, giving back the newest block, chunks, marks and resets (docs/memory.md, Allocators).
TEST(Hosted, AllocatesFromArenas)
{
	run_hosted("arena", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/memory's copy between slices: the smaller count, elements whole, overlapping sources, and empty slices.
TEST(Hosted, CopiesBetweenSlices)
{
	const HostedOutput checked = run_hosted("memory_copy", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("3 tests: 3 passed, 0 failed"), std::string::npos) << checked.output;
}

// std/memory's SharedPtr, WeakPtr and LocalPtr (docs/memory.md, Shared Ownership).
TEST(Hosted, SharesOwnership)
{
	run_hosted("shared", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Defaults in function types: through names, values, fields and an Allocator (docs/functions.md).
TEST(Hosted, UsesFunctionTypesDefaults)
{
	run_hosted("function_type_defaults", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Optional function types written in place: (fn(n: int) -> int)? (docs/functions.md).
TEST(Hosted, TakesOptionalFunctions)
{
	run_hosted("optional_functions", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Optionals that start zeroed are None: left out of a literal, in an array, declared without a value (docs/types.md, Optional Types).
TEST(Hosted, StartsOptionalsAsNone)
{
	run_hosted("optional_defaults", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Results whose types are in parentheses, like an optional view ((mut u8[])?), alone, named and listed.
TEST(Hosted, ReturnsParenthesizedTypes)
{
	run_hosted("parenthesized_results", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/crypto's ChaCha20-Poly1305 and AES-256-GCM, with and without AES-NI, against known values, and OpenSSH's
// chacha20-poly1305@openssh.com sealing and opening packets.
TEST(Hosted, AuthenticatedEncryption)
{
	run_hosted("aead", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/crypto's ML-KEM-768 against NIST's ACVP vectors and Wycheproof's: key pairs, encapsulation, decapsulation with
// implicit rejection, and the keys' checks.
TEST(Hosted, MlKem)
{
	const HostedOutput checked = run_hosted("ml_kem", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("6 tests: 6 passed, 0 failed"), std::string::npos) << checked.output;
}

// std/ssh's two ends talking in memory: logging in with a key and a password, a host key refused, data both ways under
// every exchange and cipher with a key exchange again on the way, a changed packet refused, ssh-keygen's keys read and
// written; a NEWKEYS before the reply, a peer without strict key exchange and a second key exchange before logging
// in refused; and any bytes taken.
TEST(Hosted, Ssh)
{
	const HostedOutput checked = run_hosted("ssh", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("12 tests: 12 passed, 0 failed"), std::string::npos) << checked.output;
}

/*
 * std/fonts reading Noto Sans and Noto Sans Mono: tables, character maps, advances, outlines with composites, GPOS
 * kerning, measuring and wrapping, against references read with Python; fonts kept on the heap; and any bytes taken
 * as a font.
 */
TEST(Hosted, Fonts)
{
	const HostedOutput checked = run_hosted("fonts", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("8 tests: 8 passed, 0 failed"), std::string::npos) << checked.output;
}

/*
 * std/audio: samples decoded and encoded in each format, mixed, clipped and remixed; resampled, a tone keeping its
 * frequency and level, what's above the lower rate's half not folding back, the same however it's blocked; WAV files
 * written and read, as others write them, refused when they aren't, and any bytes read without harm.
 */
TEST(Hosted, Audio)
{
	const HostedOutput checked = run_hosted("audio", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("10 tests: 10 passed, 0 failed"), std::string::npos) << checked.output;
}

/*
 * add_overflows, subtract_overflows and multiply_overflows say when signed and unsigned arithmetic overflows, and
 * std:math's checked_ ones give null then, at compile time and run time, optimized or not.
 */
TEST(Hosted, CheckedArithmetic)
{
	run_hosted("checked_arithmetic", hemera::TargetStackCheck::Off, 42);
	run_hosted("checked_arithmetic", hemera::TargetStackCheck::Off, 42, "", false, false, false, {}, false, "", "", false, "", true);
}

/*
 * Float-to-integer casts saturate, NaN to 0, scalars and vectors, at compile time and run time, optimized or not; and
 * intrinsics.to_integer_unchecked converts within range as a cast does.
 */
TEST(Hosted, FloatCasts)
{
	run_hosted("float_casts", hemera::TargetStackCheck::Off, 42);
	run_hosted("float_casts", hemera::TargetStackCheck::Off, 42, "", false, false, false, {}, false, "", "", false, "", true);
}

/*
 * docs/types.md, Variables: a local declared with --- has nothing written to it, where one declared without a value is
 * zeroed. Looked at in the LLVM IR, before anything's optimized.
 */
TEST(Hosted, LeavesUninitializedLocalsAlone)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;
	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "uninitialized");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("uninitialized"));
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.stack_check = hemera::TargetStackCheck::Off;
	options.optimization_level = hemera::OptimizationLevel::O0;
	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0);
	ASSERT_TRUE(hemera::generate_program(program_info.get(), options, module));
	llvm::LLVMContext llvm_context;
	std::unique_ptr<llvm::Module> lowered = hemera::lower_to_llvm(module, llvm_context, options);
	ASSERT_NE(lowered, nullptr);

	const auto writes = [&](std::string_view name) {
		int count = 0;
		llvm::Function* function = lowered->getFunction(name);
		EXPECT_NE(function, nullptr) << name;
		for (llvm::BasicBlock& block : *function) {
			for (llvm::Instruction& instruction : block) {
				count += llvm::isa<llvm::MemSetInst>(instruction) || llvm::isa<llvm::StoreInst>(instruction) ? 1 : 0;
			}
		}
		return count;
	};
	EXPECT_EQ(writes("left_alone"), 0);
	EXPECT_EQ(writes("zeroed"), 1);
	module.erase();
}

/*
 * docs/types.md, f16: every f16 to and from f32 and f64, and what's halfway between two and either side of it, at
 * compile time and run time, optimized or not, which x86-64 without F16C does through functions the compiler defines.
 */
TEST(Hosted, ConvertsHalfFloats)
{
	run_hosted("half_conversions", hemera::TargetStackCheck::Off, 42);
	run_hosted("half_conversions", hemera::TargetStackCheck::Off, 42, "", false, false, false, {}, false, "", "", false, "", true);
}

/*
 * A struct literal larger than a selection DAG node's operands, assigned into an element: stored a part at a time, and
 * built at -O0 too, where the unused whole value it was made from crashed instruction selection.
 */
TEST(Hosted, LargeLiterals)
{
	run_hosted("large_literals", hemera::TargetStackCheck::Off, 42);
	run_hosted("large_literals", hemera::TargetStackCheck::Off, 42, "", false, false, false, {}, false, "", "", false, "", true);
}

/*
 * std/canvas's coverage summed to shapes' areas; the fill rules, strokes with each cap and dashed, transforms, clips,
 * damage, gradients, images and text from the glyph cache; any path drawn without harm, and anything drawn under any
 * transform and clip.
 */
TEST(Hosted, Canvas)
{
	const HostedOutput checked = run_hosted("canvas", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("9 tests: 9 passed, 0 failed"), std::string::npos) << checked.output;
}

/*
 * std/ui driven by frames of synthetic input: layout's sizes, wrapped text, buttons, check boxes and focus, a text
 * field's editing and undo, a virtualized list, draw lists compared for damage, state dropped with its widget, frames
 * painted, duplicate IDs, selectors; and any input taken.
 */
TEST(Hosted, Ui)
{
	const HostedOutput checked = run_hosted("ui", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("14 tests: 14 passed, 0 failed"), std::string::npos) << checked.output;
}

// std/ui/layout on its own: a row shared, content measured and wrapped, shrinking, scrolling, and bad indexes.
TEST(Hosted, UiLayout)
{
	const HostedOutput checked = run_hosted("ui_layout", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("10 tests: 10 passed, 0 failed"), std::string::npos) << checked.output;
}

// std/crypto's X25519 and Ed25519 against known values, with bad keys and signatures refused.
TEST(Hosted, Curves)
{
	run_hosted("curves", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/crypto's Argon2id against known values, its memory from new_array, and bad parameters refused.
TEST(Hosted, PasswordHashes)
{
	run_hosted("argon2", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std/crypto's constant-time functions built with --valgrind-secrets, whose requests to Valgrind do
 * nothing outside it; linux_tests.py runs them under Memcheck.
 */
TEST(Hosted, MarksSecretsForValgrind)
{
	run_hosted("ctgrind", hemera::TargetStackCheck::Off, 42, "", false, false, true);
}

// std/crypto against Project Wycheproof's vectors: X25519, Ed25519, both AEADs, HMAC and HKDF.
TEST(Hosted, Wycheproof)
{
	run_hosted("wycheproof", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std/crypto's primitives for TLS and NTS against Project Wycheproof's vectors: SHA-384's HMAC and
 * HKDF, AES-128-GCM, AES-SIV, P-256's ECDH and ECDSA, P-384's ECDSA, and RSA's signatures.
 */
TEST(Hosted, WycheproofForTls)
{
	run_hosted("wycheproof_tls", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std/crypto's DER, PEM and X.509: chains from a test authority validated to their anchors, bad ones
 * refused for their reasons, and host names matched.
 */
TEST(Hosted, Certificates)
{
	run_hosted("x509", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/crypto's hashes, HMAC and HKDF against known values (std/crypto).
TEST(Hosted, Hashes)
{
	run_hosted("hashes", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Secrets: constant-time comparisons, choices without a branch, and wiping (docs/memory.md, Secrets).
TEST(Hosted, KeepsSecrets)
{
	run_hosted("secrets", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// for loops with #reverse, last to first (docs/control_flow.md, Range-based for).
TEST(Hosted, ReversesLoops)
{
	run_hosted("reverse_loops", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// switch with #fall_through, chained, stopped by break, and in a loop (docs/control_flow.md, Switch).
TEST(Hosted, FallsThroughCases)
{
	run_hosted("fall_through", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// #threaded_dispatch changes only how fast a function's switches jump (docs/directives.md): an interpreter with it runs
// random programs as the same one without it does.
TEST(Hosted, ThreadsDispatch)
{
	run_hosted("threaded_dispatch", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Endian-specific integers and floats in their own byte order, read and computed as their native types (docs/types.md).
TEST(Hosted, StoresEndianSpecificTypesInTheirOrder)
{
	run_hosted("endian_types", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// A ring linked by relative pointers, copied whole and walked at its new address (docs/types.md, Relative Pointers).
TEST(Hosted, FollowsRelativePointersWhereTheyAre)
{
	run_hosted("relative_pointers", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// A relative pointer set to point at itself, offset 0, fails the store's check (docs/types.md, Relative Pointers).
TEST(Hosted, RefusesARelativePointerToItself)
{
	const HostedOutput written = run_hosted("relative_to_itself", hemera::TargetStackCheck::Off, 134);
	EXPECT_TRUE(written.error.starts_with("assertion failed: a relative pointer is set to point at itself")) << written.error;
	EXPECT_NE(written.error.find("relative_to_itself.hsc:19:"), std::string::npos) << written.error;
}

// match and switch on strings, including #fall_through and case _ (docs/control_flow.md).
TEST(Hosted, MatchesStrings)
{
	run_hosted("string_cases", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// OS and TARGET_ARCH compared where the program runs, and in constants, as #if compares them.
TEST(Hosted, ComparesTargetConstants)
{
	run_hosted("target_constants", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Fixed arrays, structs and tagged unions compared with == and != (docs/types.md, Equality).
TEST(Hosted, ComparesArraysStructsAndUnions)
{
	run_hosted("equality", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Two optionals compared, equal when both hold nothing or both hold equal values (docs/types.md, Optionals).
TEST(Hosted, ComparesOptionals)
{
	run_hosted("optional_comparisons", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Type values with ==, types_are_aliases and size_of, at compile time and run time (docs/types.md, Type Values).
TEST(Hosted, ComparesTypeValues)
{
	run_hosted("type_values", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// new's and new_array's values, static arrays of structs and generics' variables start with their fields' defaults, as
// has_defaults says (docs/types.md, Structs).
TEST(Hosted, StartsNewValuesWithDefaults)
{
	run_hosted("new_defaults", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Struct fields defaulting to floats, strings, functions, named constants of any type, arithmetic on floats, and array
// and struct literals of constants (docs/types.md, Default Values).
TEST(Hosted, DefaultsFieldsToAnyConstant)
{
	run_hosted("field_defaults", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * Fields' defaults that are views of arrays or anys, kept in constant memory, and optionals starting with a value, for
 * new, literals, variables, nested structs, arrays of structs and constants (docs/types.md, Default Values)
 */
TEST(Hosted, DefaultsFieldsToViewsAndOptionals)
{
	run_hosted("pointed_defaults", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// #run as an array's count, multi-dimensional array types as values, a string literal's members, #file_path.
TEST(Hosted, ComputesConstantSizes)
{
	run_hosted("constant_sizes", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Complex numbers and quaternions: imaginary literals, arithmetic, parts, mixing, casts, std's conjugate and magnitude.
TEST(Hosted, ComputesWithComplexNumbersAndQuaternions)
{
	run_hosted("composites", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Variadic parameters with others after them, split where a value stops fitting (docs/functions.md, Variable Arguments).
TEST(Hosted, SplitsVariadicGroups)
{
	run_hosted("variadic_groups", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// ~ of an untyped constant, worked out in the type it's used as (docs/operators.md).
TEST(Hosted, ComplementsConstantsInTheirType)
{
	run_hosted("complement_constants", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Compile-time code calls its own of several functions called the same, in the program's one library of compiled code.
TEST(Hosted, RunsFunctionsOfOneNameApart)
{
	run_hosted("same_names", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Several names in one declaration, each with its value (docs/functions.md).
TEST(Hosted, DeclaresSeveralNames)
{
	run_hosted("several_names", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Pointers to mut views, the view's own mut kept in parentheses (docs/types.md, Mutability).
TEST(Hosted, PointsToMutViews)
{
	run_hosted("mut_view_pointers", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// #insert and macro calls in generic bodies, expanded for each instance (docs/compilation.md, Code Values).
TEST(Hosted, InsertsIntoGenericBodies)
{
	run_hosted("generic_insertions", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Types declared inside functions, seen in their blocks, each generic instance's its own (docs/types.md).
TEST(Hosted, DeclaresTypesInFunctions)
{
	run_hosted("local_types", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/reflection's as_text, numbers written into storage the caller gives.
TEST(Hosted, WritesValuesAsText)
{
	run_hosted("reflection_text", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// #union struct literals, setting the member they name (docs/types.md, Structs).
TEST(Hosted, BuildsUnionLiterals)
{
	run_hosted("union_literals", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// b16, b32 and b64 with !, widened and as conditions (docs/types.md).
TEST(Hosted, NegatesWideBooleans)
{
	run_hosted("wide_booleans", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Multiline strings: their lines joined by newlines, as written (docs/types.md, Strings).
TEST(Hosted, JoinsMultilineStrings)
{
	run_hosted("multiline_strings", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// The memory functions the compiler defines, memcpy, memmove and memset a word at a time where they can, against a
// byte at a time at every alignment.
TEST(Hosted, CopiesAndFillsMemory)
{
	const HostedOutput checked = run_hosted("memory_functions", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	EXPECT_NE(checked.output.find("3 tests: 3 passed, 0 failed"), std::string::npos) << checked.output;
}

// Vectors, their intrinsics, and AES-NI and PCLMULQDQ where the CPU has them (docs/types.md, Vectors).
TEST(Hosted, RunsVectors)
{
	run_hosted("vectors", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Integer literals at the edges of their types' ranges, kept exactly (docs/types.md, Number Formats).
TEST(Hosted, KeepsIntegerLiterals)
{
	run_hosted("integer_ranges", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std/os's run_process: output, error output, exit codes, a missing program, and quoting.
TEST(Hosted, RunsProcesses)
{
	run_hosted("processes", hemera::TargetStackCheck::Off);
}

// std/maps' HashMap, made with the hash function it uses, std's and one of its own; in-place values, entries, HashSet
TEST(Hosted, UsesHashMaps)
{
	run_hosted("maps", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/compilation.md, Code Values: quotes made at compile time, with code, types and literals spliced in.
TEST(Hosted, MakesCodeValues)
{
	run_hosted("code_values", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/compilation.md, Code Values: code made at compile time, put in a body as statements and expressions.
TEST(Hosted, InsertsCode)
{
	run_hosted("inserted_code", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/compilation.md, Code Values: declarations at the top level, fields, variants, members, patterns and cases.
TEST(Hosted, InsertsDeclarations)
{
	run_hosted("inserted_declarations", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// A name two imports declare, which the package's own #insert declares too: its own, whenever the insert is done.
TEST(Hosted, PrefersInsertedOverImports)
{
	run_hosted("inserted_over_imports", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * docs/memory.md, Secrets: an optional and a result of a #secret type given back and branched on, or_return's fallback
 * leaving what it gives public, and a #secret type's memory wiped before it's freed.
 */
TEST(Hosted, HoldsSecrets)
{
	run_hosted("secret_holders", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * docs/memory.md, Pointers to the Stack: what calls give back, from their bodies: given views of the stack, giving back
 * what's on the heap, kept by an #escaping parameter and returned, through calls that call each other.
 */
TEST(Hosted, ReturnsFromTheHeap)
{
	run_hosted("returns_from_heap", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * docs/control_flow.md, Compute Blocks: give from loops and nested blocks, break and continue passing through, what's
 * deferred running as give leaves, or_else's fallback that returns, and a match arm's value.
 */
TEST(Hosted, ComputesValues)
{
	run_hosted("compute_blocks", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/compilation.md, Code Values: #insert among a generic struct's fields and a generic union's variants.
TEST(Hosted, InsertsIntoGenericTypes)
{
	run_hosted("generic_type_insertions", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * docs/types.md, Types Declared in Functions: generic types declared in a function, generic or not, using the
 * function's parameters, with two of its instances checked at once.
 */
TEST(Hosted, DeclaresGenericTypesInFunctions)
{
	run_hosted("local_generic_types", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/functions.md, Nesting Functions: generic functions declared in a function, plain or generic.
TEST(Hosted, DeclaresGenericFunctionsInFunctions)
{
	run_hosted("local_generic_functions", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// runtime.in_image: whether an address is in the program's image, from its headers, as a literal is and the heap isn't.
TEST(Hosted, FindsWhatsInTheImage)
{
	run_hosted("in_image", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/types.md, Schemas: std's schema, a type's canonical description and its hash, alike at compile and run time;
// values rendered back by their schemas; and base's BLAKE3 against std's.
TEST(Hosted, HashesSchemas)
{
	run_hosted("schemas", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// std's c_string: a cstring's length and text, looking no further than a limit for its zero.
TEST(Hosted, ReadsCStringsWithinALimit)
{
	run_hosted("c_strings", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * Constants holding strings and views of arrays made in place, #file_data's among them: worked out by running code,
 * whose temporaries they point to, and kept in the program without running any (docs/directives.md)
 */
TEST(Hosted, KeepsViewsInConstants)
{
	run_hosted("constant_views", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/types.md, Structs (#union): constants of #union structs, given members overlapping others.
TEST(Hosted, MakesUnionConstants)
{
	run_hosted("union_constants", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/types.md, Optionals: constants holding optionals of structs, in structs and arrays, which take each Some's shape.
TEST(Hosted, MakesOptionalConstants)
{
	run_hosted("optional_constants", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/operators.md, Optional operators: a member, an element or a chain of them after ?, like f()?.x.
TEST(Hosted, ReadsWhatUnwrapGives)
{
	run_hosted("unwrap_member", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Compile-time code describing a type waits for what's held by value, like a call's Result and its Ok's struct.
TEST(Hosted, DescribesWhenLaidOut)
{
	run_hosted("described_when_laid_out", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * An #insert describing a type that points back at the struct it's in: not waited for, and that struct's
 * description, made while it was still being made, is made again once it's whole.
 */
TEST(Hosted, DescribesWhileInserting)
{
	run_hosted("described_while_inserting", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/operators.md, docs/functions.md: members of parentheses, generic variants, shorthands, nested functions.
TEST(Hosted, HandlesExpressionForms)
{
	run_hosted("expression_forms", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/types.md, Mutability: what can be changed only when given mut.
TEST(Hosted, ChangesOnlyWhatsMut)
{
	run_hosted("mutability", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/compilation.md, Code Values: enum members and fields named by #insert in a quote, and reached by one.
TEST(Hosted, InsertsMemberNames)
{
	run_hosted("inserted_member_names", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/compilation.md, Macros: #macro functions called with !, their code put in place hygienically.
TEST(Hosted, ExpandsMacros)
{
	run_hosted("macros", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/compilation.md, Code Values: functions made from a table, with names, parameters and arguments made from data.
TEST(Hosted, GeneratesFunctions)
{
	run_hosted("generated_functions", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// docs/formatting.md: names outside ASCII, of any script, as types, fields, enum members, functions and locals.
TEST(Hosted, UsesUnicodeNames)
{
	run_hosted("unicode_names", hemera::TargetStackCheck::Off, 0, "", true, false, false, {}, true);
}

/*
 * std/io's printing, to standard output and error, and the standard logger the hosted context starts
 * with: what the program writes is in output.txt and error.txt in its scenario folder.
 */
TEST(Hosted, WritesOutput)
{
	const HostedOutput written = run_hosted("output", hemera::TargetStackCheck::Off);
	EXPECT_EQ(written.output, read_file(scenario("output") / "output.txt"));
	EXPECT_EQ(written.error, read_file(scenario("output") / "error.txt"));
}

// Generics with constraints, used the ways they allow, generated and run.
TEST(Hosted, UsesConstrainedGenerics)
{
	run_hosted("constraints", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// The hosted context's clock and random numbers, from the system.
TEST(Hosted, UsesSystemClockAndRandom)
{
	run_hosted("system", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

// Dynamic arrays, from a counting allocator that checks every block is given back.
TEST(Hosted, UsesDynamicArrays)
{
	run_hosted("arrays", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
}

/*
 * std's general-purpose packages: strings, time's calendar, memory's SharedPtr, and logger, whose
 * lines are in output.txt and error.txt in the scenario folder.
 */
TEST(Hosted, UsesStdLibrary)
{
	const HostedOutput written = run_hosted("library", hemera::TargetStackCheck::Off);
	EXPECT_EQ(written.output, read_file(scenario("library") / "output.txt"));
	EXPECT_EQ(written.error, read_file(scenario("library") / "error.txt"));
}

/*
 * std/os: the program's arguments, an environment variable with a character outside ASCII, and
 * files and folders it makes in the current directory and removes again; paths taken apart, joined and
 * normalized, folders made all the way down, listed all the way down, a file copied, a sleep
 * timed, CPUs counted and lines read; temporary files and folders made under the system's temporary folder,
 * a file's metadata, and environment variables set, listed and removed.
 */
TEST(Hosted, UsesFilesAndArguments)
{
	// What a run that stopped part way left behind, which the program would find already there
	for (const char* left : { "hemera_files_test", "hemera_directory_test", "hemera_directory_moved", "hemera_paths_test" }) {
		std::error_code ignored;
		std::filesystem::remove_all(left, ignored);
	}
	_wputenv_s(L"HEMERA_FILES_TEST", L"h\u00e9llo");
	run_hosted("files", hemera::TargetStackCheck::Off, 42, "alpha \"two words\" \"\"");
	_wputenv_s(L"HEMERA_FILES_TEST", L"");
}

// A failed assertion, with the hosted context's handler: the failure, where it was and the stack, then ASSERTION_EXIT_CODE.
TEST(Hosted, ReportsFailedAssertion)
{
	const HostedOutput written = run_hosted("assertion", hemera::TargetStackCheck::Off, 134);
	EXPECT_TRUE(written.output.empty());
	EXPECT_TRUE(written.error.starts_with("assertion failed: count must be positive\n    at ")) << written.error;
	EXPECT_NE(written.error.find("assertion.hsc:10:18, in check\n    0x"), std::string::npos) << written.error;
}

/*
 * Integer division and shifts at their edges (docs/operators.md): the signed minimum over -1 wraps, and shifts by the
 * width or more give 0 or the sign, at compile time and at run time, optimized and not.
 */
TEST(Hosted, DefinesIntegerEdges)
{
	run_hosted("integer_edges", hemera::TargetStackCheck::Off, 42);
	run_hosted("integer_edges", hemera::TargetStackCheck::Off, 42, "", false, false, false, {}, false, "", "", false, "", true);
}

// A division by a 0 found at run time fails its check through the assertion handler, where it is, not as the CPU's fault.
TEST(Hosted, ReportsDivisionByZero)
{
	const HostedOutput written = run_hosted("division_by_zero", hemera::TargetStackCheck::Off, 134);
	EXPECT_TRUE(written.error.starts_with("assertion failed: integer division by zero\n    at ")) << written.error;
	EXPECT_NE(written.error.find("division_by_zero.hsc:12:"), std::string::npos) << written.error;
}

/*
 * A hardware fault is reported by the runtime's handler (base's runtime/faults.hsc), the faulting function named with
 * debug info, and the process still ends with the fault's own code: an access violation, then an illegal instruction.
 */
TEST(Hosted, ReportsFaults)
{
	const HostedOutput read = run_hosted("fault_report", hemera::TargetStackCheck::Off, static_cast<int>(0xC0000005u), "read", true);
	EXPECT_TRUE(read.error.starts_with("fault: access violation reading address 0x0\n    0x")) << read.error;
	EXPECT_NE(read.error.find("  fault_report.main+0x"), std::string::npos) << read.error;
	EXPECT_NE(read.error.find("(hemera --symbolize="), std::string::npos) << read.error;
	const HostedOutput trapped = run_hosted("fault_report", hemera::TargetStackCheck::Off, static_cast<int>(0xC000001Du), "trap");
	EXPECT_TRUE(trapped.error.starts_with("fault: illegal instruction\n    0x")) << trapped.error;
}

/*
 * The same with debug info: each frame is named at run time, from the program's table of its
 * functions, and hemera --symbolize turns the offsets into files and lines from its PDB, assert
 * and check inlined into main.
 */
TEST(Hosted, NamesFramesWithDebugInfo)
{
	const HostedOutput written = run_hosted("assertion", hemera::TargetStackCheck::Off, 134, "", true);
	EXPECT_NE(written.error.find("  assertion.main+0x"), std::string::npos) << written.error;
	EXPECT_NE(written.error.find("(hemera --symbolize="), std::string::npos) << written.error;
	// The offsets the trace gave, one a line
	std::vector<std::string> offsets;
	std::istringstream lines(written.error);
	for (std::string line; std::getline(lines, line);) {
		if (line.starts_with("    0x")) {
			offsets.push_back(line.substr(4, line.find_first_of(" \r", 4) - 4));
		}
	}
	ASSERT_FALSE(offsets.empty()) << written.error;
	std::ostringstream symbolized;
	EXPECT_EQ(hemera::symbolize(written.executable, offsets, symbolized), 0);
	const std::string frames = symbolized.str();
	EXPECT_NE(frames.find("runtime.assert at <base>/runtime/assertion.hsc:"), std::string::npos) << frames;
	EXPECT_NE(frames.find("assertion.check at "), std::string::npos) << frames;
	EXPECT_NE(frames.find("assertion.hsc:10, inlined"), std::string::npos) << frames;
	EXPECT_NE(frames.find("assertion.main at "), std::string::npos) << frames;
}

/*
 * Every function base and std declare, used or not, generated for Windows, so what can't be
 * generated yet shows up before anything calls it. The program itself does nothing.
 */
TEST(Hosted, GeneratesEverything)
{
	run_hosted("everything", hemera::TargetStackCheck::Off, 42, "", false, true);
}

// Compile-time code that gives a pointer: what it points to doesn't exist in the program, so it's reported.
TEST(Hosted, ReportsPointerFromCompileTime)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;

	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "compile_time_pointer");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("compile_time_pointer"));
	options.output_name = (std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "compile_time_pointer").string();

	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0);
	EXPECT_FALSE(hemera::generate_program(program_info.get(), options, module));
	EXPECT_EQ(hemera::error_count(), 1);

	module.erase();
}

// A build package (docs/compilation.md, Build Packages): its target compiled in the same process, run through its
// check, linked, and its step run after; then the target is run.
TEST(Build, BuildsTargets)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;
	hemera::reset_build_registry();

	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_package";
	std::filesystem::create_directories(output_folder);
	const std::string output = (output_folder / "app").string();
	std::filesystem::remove(output + ".exe");
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("build_package") / "build");
	options.output_name = (output_folder / "build").string();
	options.settings = { { "output", output }, { "answer", "42" } };

	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0) << "first error: " << static_cast<int>(hemera::error_list()->front());
	ASSERT_EQ(hemera::build_registry().targets.size(), 1u);
	hemera::Allocator<> alloc;
	EXPECT_TRUE(hemera::build_targets(program_info.get(), options, alloc));
	EXPECT_EQ(hemera::error_count(), 0);
	// The check's warning and the step's
	EXPECT_EQ(std::count(hemera::warning_list()->begin(), hemera::warning_list()->end(), hemera::WarningCode::W4001), 2);
	EXPECT_EQ(std::system(std::format("\"{}.exe\"", output).c_str()), 42);

	hemera::reset_build_registry();
	module.erase();
}

/*
 * scenarios/build_permissions built, with --allow-run or without: its step runs a shell through std/os's run_process.
 * Returns whether the build worked, with the warnings it reported counted in warnings.
 */
static bool build_with_permissions(bool allow_run, size_t& warnings) {
	hemera::reset_reporting_storage();
	hemera::reset_build_registry();
	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);
	const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_permissions";
	std::filesystem::create_directories(output_folder);
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("build_permissions") / "build");
	options.output_name = (output_folder / "build").string();
	options.allow_run = allow_run;
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	hemera::kick_off_processing(program_info.get(), &options);
	hemera::Allocator<> alloc;
	const bool built = hemera::error_count() == 0 && hemera::build_targets(program_info.get(), options, alloc)
		&& hemera::error_count() == 0;
	warnings = static_cast<size_t>(std::count(hemera::warning_list()->begin(), hemera::warning_list()->end(),
		hemera::WarningCode::W4001));
	hemera::reset_build_registry();
	module.erase();
	return built;
}

// A build step granted --allow-run runs a program through std, whose own code checks the grant; a package the build
// imports isn't granted it (docs/compilation.md, Compile-Time Permissions).
TEST(Build, StepsRunProgramsThroughStdWhenAllowed)
{
	StringCacheGuard string_cache;
	size_t warnings = 0;
	EXPECT_TRUE(build_with_permissions(true, warnings));
	// Only the shell's exit code: the imported package's #run wasn't granted anything
	EXPECT_EQ(warnings, 1u);
}

// Without --allow-run, the step's run_process is refused, and the build fails.
TEST(Build, StepsCantRunProgramsWithoutAllowRun)
{
	StringCacheGuard string_cache;
	size_t warnings = 0;
	EXPECT_FALSE(build_with_permissions(false, warnings));
	EXPECT_EQ(warnings, 0u);
}

/*
 * scenarios/build_package built with the build cache in cache (docs/compilation.md, The Build Cache), its program
 * answering answer, written to output. Returns whether the build worked.
 */
static bool build_cached(const std::string& output, const std::string& answer, const std::filesystem::path& cache) {
	hemera::reset_reporting_storage();
	hemera::reset_build_registry();
	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("build_package") / "build");
	options.output_name = (std::filesystem::path(output).parent_path() / "build").string();
	options.settings = { { "output", output }, { "answer", answer } };
	options.use_cache = true;
	options.cache_folder = cache;
	hemera::kick_off_processing(program_info.get(), &options);
	hemera::Allocator<> alloc;
	const bool built = hemera::error_count() == 0 && hemera::build_targets(program_info.get(), options, alloc)
		&& hemera::error_count() == 0;
	hemera::reset_build_registry();
	module.erase();
	return built;
}

// The entries the build cache in cache holds: each a folder, under one named by its key's first two digits.
static std::vector<std::filesystem::path> cache_entries(const std::filesystem::path& cache) {
	std::vector<std::filesystem::path> entries;
	std::error_code error;
	for (const auto& group : std::filesystem::directory_iterator(cache, error)) {
		for (const auto& entry : std::filesystem::directory_iterator(group.path(), error)) {
			entries.push_back(entry.path());
		}
	}
	return entries;
}

/*
 * docs/compilation.md, The Build Cache: a program generated as one built before takes that one's outputs rather than
 * being optimized and linked again, which a planted output shows, wherever it's written.
 */
TEST(Build, TakesUnchangedProgramsFromTheCache)
{
	StringCacheGuard string_cache;
	const std::filesystem::path folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_cache";
	const std::filesystem::path cache = folder / "cache";
	std::filesystem::remove_all(folder);
	std::filesystem::create_directories(folder / "first");
	std::filesystem::create_directories(folder / "second");
	const std::string first = (folder / "first" / "app").string();
	ASSERT_TRUE(build_cached(first, "42", cache));
	EXPECT_EQ(std::system(std::format("\"{}.exe\"", first).c_str()), 42);
	const std::vector<std::filesystem::path> entries = cache_entries(cache);
	ASSERT_EQ(entries.size(), 1u);

	// What the entry holds is what a build of the same program writes, even into another folder
	const std::filesystem::path kept = entries[0] / "0";
	ASSERT_TRUE(std::filesystem::is_regular_file(kept));
	{
		std::ofstream planted(kept, std::ios::binary | std::ios::trunc);
		planted << "planted";
	}
	const std::string second = (folder / "second" / "app").string();
	ASSERT_TRUE(build_cached(second, "42", cache));
	std::ifstream taken(second + ".exe", std::ios::binary);
	const std::string bytes((std::istreambuf_iterator<char>(taken)), std::istreambuf_iterator<char>());
	EXPECT_EQ(bytes, "planted");
	EXPECT_EQ(cache_entries(cache).size(), 1u);
}

// A program generated differently, here by a setting its code reads, is built again, and kept beside the first.
TEST(Build, BuildsChangedProgramsAgain)
{
	StringCacheGuard string_cache;
	const std::filesystem::path folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_cache_changed";
	const std::filesystem::path cache = folder / "cache";
	std::filesystem::remove_all(folder);
	std::filesystem::create_directories(folder);
	const std::string output = (folder / "app").string();
	ASSERT_TRUE(build_cached(output, "42", cache));
	EXPECT_EQ(std::system(std::format("\"{}.exe\"", output).c_str()), 42);
	// The app gives 42 only for the answer "42", and 1 for any other
	ASSERT_TRUE(build_cached(output, "43", cache));
	EXPECT_EQ(std::system(std::format("\"{}.exe\"", output).c_str()), 1);
	EXPECT_EQ(cache_entries(cache).size(), 2u);
	// And back: the first is taken again
	ASSERT_TRUE(build_cached(output, "42", cache));
	EXPECT_EQ(std::system(std::format("\"{}.exe\"", output).c_str()), 42);
	EXPECT_EQ(cache_entries(cache).size(), 2u);
}

/*
 * scenarios/build_cache, copied to work/src, built with the build cache in work/cache: its app written to
 * work/out/app (or app, in work), and its check copying work/data.txt to work/out/copied.txt, but while checking
 * (extent). Returns whether the build worked.
 */
static bool build_cache_scenario(const std::filesystem::path& work,
	hemera::BuildExtent extent = hemera::BuildExtent::LINK, const std::filesystem::path& app = "out/app") {
	hemera::reset_reporting_storage();
	hemera::reset_build_registry();
	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);
	hemera::Options options;
	options.input = std::filesystem::canonical(work / "src" / "build");
	options.output_name = (work / "out" / "build").string();
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.settings = { { "output", (work / app).string() }, { "data", (work / "data.txt").string() },
		{ "written", (work / "out" / "copied.txt").string() } };
	options.use_cache = true;
	options.cache_folder = work / "cache";
	options.build_extent = extent;
	hemera::kick_off_processing(program_info.get(), &options);
	hemera::Allocator<> alloc;
	const bool built = hemera::error_count() == 0 && hemera::build_targets(program_info.get(), options, alloc)
		&& hemera::error_count() == 0;
	hemera::reset_build_registry();
	module.erase();
	return built;
}

static std::string read_whole(const std::filesystem::path& path) {
	std::ifstream file(path, std::ios::binary);
	return std::string((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
}

static void write_whole(const std::filesystem::path& path, std::string_view bytes) {
	std::ofstream file(path, std::ios::binary | std::ios::trunc);
	file << bytes;
}

/*
 * docs/compilation.md, The Build Cache: a target whose every file is as it was isn't checked or built again; what its
 * build's check wrote is written again, and its outputs copied, as a planted copy shows. A file its check reads, or
 * one its program takes in with #file_data, changed, and it's built again.
 */
TEST(Build, SkipsTargetsWhoseFilesAreAsTheyWere)
{
	StringCacheGuard string_cache;
	const std::filesystem::path work = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_cache_targets";
	std::filesystem::remove_all(work);
	std::filesystem::create_directories(work / "out");
	std::filesystem::copy(scenario("build_cache"), work / "src", std::filesystem::copy_options::recursive);
	write_whole(work / "data.txt", "first");
	const std::string app = (work / "out" / "app.exe").string();

	ASSERT_TRUE(build_cache_scenario(work));
	EXPECT_EQ(std::system(std::format("\"{}\"", app).c_str()), 42);
	EXPECT_EQ(read_whole(work / "out" / "copied.txt"), "first");

	// The target's entry is the one with a record; what its check wrote is kept beside it, as w0
	std::filesystem::path kept;
	for (const std::filesystem::path& entry : cache_entries(work / "cache")) {
		if (std::filesystem::is_regular_file(entry / "record")) {
			kept = entry / "w0";
		}
	}
	ASSERT_TRUE(std::filesystem::is_regular_file(kept));
	write_whole(kept, "planted");
	std::filesystem::remove(app);
	std::filesystem::remove(work / "out" / "copied.txt");
	ASSERT_TRUE(build_cache_scenario(work));
	EXPECT_EQ(read_whole(work / "out" / "copied.txt"), "planted") << "the check ran, though nothing changed";
	EXPECT_EQ(std::system(std::format("\"{}\"", app).c_str()), 42);

	// What the check reads changed: it runs again
	write_whole(work / "data.txt", "second");
	ASSERT_TRUE(build_cache_scenario(work));
	EXPECT_EQ(read_whole(work / "out" / "copied.txt"), "second");

	// What #file_data takes in changed: the app is built again, and exits with the new byte
	write_whole(work / "src" / "app" / "answer.txt", "+");
	ASSERT_TRUE(build_cache_scenario(work));
	EXPECT_EQ(std::system(std::format("\"{}\"", app).c_str()), 43);
}

/*
 * docs/compilation.md, Targets as They Were: a file added to one of a target's packages, every file before it as it
 * was, builds the target again. One that doesn't compile fails the build, where a target replayed would pass.
 */
TEST(Build, BuildsTargetsAgainWhenAPackageGainsAFile)
{
	StringCacheGuard string_cache;
	const std::filesystem::path work = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_cache_added_file";
	std::filesystem::remove_all(work);
	std::filesystem::create_directories(work / "out");
	std::filesystem::copy(scenario("build_cache"), work / "src", std::filesystem::copy_options::recursive);
	write_whole(work / "data.txt", "first");
	const std::string app = (work / "out" / "app.exe").string();

	ASSERT_TRUE(build_cache_scenario(work));
	EXPECT_EQ(std::system(std::format("\"{}\"", app).c_str()), 42);

	write_whole(work / "src" / "app" / "added.hsc", "package app\n\nadded :: fn( {\n");
	EXPECT_FALSE(build_cache_scenario(work)) << "the target was replayed without its new file";

	std::filesystem::remove(work / "src" / "app" / "added.hsc");
	ASSERT_TRUE(build_cache_scenario(work));
	EXPECT_EQ(std::system(std::format("\"{}\"", app).c_str()), 42);
}

/*
 * docs/compilation.md, Build Packages: a target's output's folder is made as it's built, but not while checking, when
 * compiler.checking() tells compile-time code to write nothing too.
 */
TEST(Build, MakesOutputFoldersButWritesNothingWhileChecking)
{
	StringCacheGuard string_cache;
	const std::filesystem::path work = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_output_folders";
	std::filesystem::remove_all(work);
	std::filesystem::create_directories(work);
	std::filesystem::copy(scenario("build_cache"), work / "src", std::filesystem::copy_options::recursive);
	write_whole(work / "data.txt", "first");
	const std::filesystem::path app = std::filesystem::path("made") / "inside" / "app";

	ASSERT_TRUE(build_cache_scenario(work, hemera::BuildExtent::CHECK, app));
	EXPECT_FALSE(std::filesystem::exists(work / "made")) << "a check made the output's folder";
	EXPECT_FALSE(std::filesystem::exists(work / "out" / "copied.txt")) << "the check wrote while checking";

	std::filesystem::create_directories(work / "out");
	ASSERT_TRUE(build_cache_scenario(work, hemera::BuildExtent::LINK, app));
	EXPECT_EQ(std::system(std::format("\"{}\"", (work / app).string() + ".exe").c_str()), 42);
	EXPECT_EQ(read_whole(work / "out" / "copied.txt"), "first");
}

// hemera --check on a build package: its target checked and run through the build's check, then nothing built or run.
TEST(Build, ChecksTargetsWithoutBuildingThem)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;
	hemera::reset_build_registry();

	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_package_checked";
	std::filesystem::remove_all(output_folder);
	std::filesystem::create_directories(output_folder);
	const std::string output = (output_folder / "app").string();
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("build_package") / "build");
	options.output_name = (output_folder / "build").string();
	options.settings = { { "output", output }, { "answer", "42" } };
	options.build_extent = hemera::BuildExtent::CHECK;

	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0) << "first error: " << static_cast<int>(hemera::error_list()->front());
	hemera::Allocator<> alloc;
	EXPECT_TRUE(hemera::build_targets(program_info.get(), options, alloc));
	EXPECT_EQ(hemera::error_count(), 0);
	// The check's warning, kept as a record, and not the step's
	std::vector<std::string> warnings;
	for (const hemera::Diagnostic& diagnostic : hemera::diagnostics()) {
		if (hemera::Severity::WARNING == diagnostic.severity) {
			warnings.push_back(diagnostic.message);
		}
	}
	ASSERT_EQ(warnings.size(), 1u);
	EXPECT_TRUE(warnings[0].ends_with(". checked app")) << warnings[0];
	EXPECT_TRUE(std::filesystem::is_empty(output_folder)) << "a check writes nothing";

	hemera::reset_build_registry();
	module.erase();
}

/*
 * docs/compilation.md, Build Checks: a check's ProgramInfo has its constants' values only when the build's code names
 * PackageInfo.constants; find_constant gives one either way.
 */
TEST(Build, DescribesConstantsValuesOnlyForChecksNamingThem)
{
	// The warning the build's check reports, and whether the build's code named PackageInfo.constants
	auto check = [](std::string_view build, std::string& warning, bool& named) {
		hemera::reset_reporting_storage();
		hemera::reset_build_registry();
		mlir::MLIRContext context;
		context.loadDialect<mlir::BuiltinDialect>();
		context.loadDialect<hmir::HemeraDialect>();
		mlir::OpBuilder builder(&context);
		mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
		auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);
		const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_constants";
		std::filesystem::create_directories(output_folder);
		hemera::Options options;
		options.input = std::filesystem::canonical(scenario("build_constants") / build);
		options.output_name = (output_folder / "build").string();
		options.settings = { { "output", (output_folder / "app").string() } };
		options.build_extent = hemera::BuildExtent::CHECK;
		hemera::kick_off_processing(program_info.get(), &options);
		ASSERT_EQ(hemera::error_count(), 0) << "first error: " << static_cast<int>(hemera::error_list()->front());
		hemera::Allocator<> alloc;
		EXPECT_TRUE(hemera::build_targets(program_info.get(), options, alloc));
		EXPECT_EQ(hemera::error_count(), 0);
		for (const hemera::Diagnostic& diagnostic : hemera::diagnostics()) {
			if (hemera::Severity::WARNING == diagnostic.severity) {
				warning = diagnostic.message;
			}
			else {
				ADD_FAILURE() << diagnostic.message;
			}
		}
		named = program_info->names_package_constants;
		hemera::reset_build_registry();
		module.erase();
	};
	StringCacheGuard string_cache;
	std::string warning;
	bool named = false;
	check("named", warning, named);
	EXPECT_TRUE(named);
	EXPECT_TRUE(warning.ends_with("LIMIT is 7, GREETING is hello")) << warning;
	warning.clear();
	check("unnamed", warning, named);
	EXPECT_FALSE(named) << "find_constant isn't PackageInfo.constants";
	EXPECT_TRUE(warning.ends_with("LIMIT is 7")) << warning;
}

// hemera --index on a build package: each target's names recorded while it's checked, merged into one index.
TEST(Build, IndexesEveryTarget)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;
	hemera::reset_build_registry();

	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);
	program_info->name_uses = std::make_shared<hemera::NameUses>();

	const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_package_indexed";
	std::filesystem::create_directories(output_folder);
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("build_package") / "build");
	options.output_name = (output_folder / "build").string();
	options.settings = { { "output", (output_folder / "app").string() }, { "answer", "42" } };
	options.build_extent = hemera::BuildExtent::CHECK;

	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0) << "first error: " << static_cast<int>(hemera::error_list()->front());
	hemera::Allocator<> alloc;
	hemera::NameIndex index;
	EXPECT_TRUE(hemera::build_targets(program_info.get(), options, alloc, &index));
	hemera::add_to_index(index, *program_info, options);

	// Uses in the build's own code and in its target's, which isn't under the build's folder
	size_t in_build = 0;
	size_t in_app = 0;
	for (const auto& [use, target] : index.uses) {
		in_build += use.file.ends_with("build/build.hsc") ? 1 : 0;
		in_app += use.file.ends_with("app/app.hsc") ? 1 : 0;
		EXPECT_TRUE(index.declarations.contains(target)) << use.file << ":" << use.offset;
	}
	EXPECT_GT(in_build, 0u);
	EXPECT_GT(in_app, 0u);
	// The target's files, with which target reads them
	bool app_read = false;
	for (const auto& [file, readers] : index.readers) {
		app_read = app_read || (file.ends_with("app/app.hsc") && readers.contains("app"));
	}
	EXPECT_TRUE(app_read);
	// And it's JSON that names both files, and the target
	const std::string json = hemera::index_json(index);
	EXPECT_NE(json.find("\"targets\":[\"app\"]"), std::string::npos);
	EXPECT_TRUE(json.starts_with("{\"version\":1,\"files\":["));
	EXPECT_NE(json.find("app/app.hsc\""), std::string::npos);

	hemera::reset_build_registry();
	module.erase();
}

// hemera --targets: only the targets named are checked; one the build doesn't have is an error (E4047).
TEST(Build, ChecksOnlyTheTargetsNamed)
{
	for (const bool known : { true, false }) {
		hemera::reset_reporting_storage();
		StringCacheGuard string_cache;
		hemera::reset_build_registry();

		mlir::MLIRContext context;
		context.loadDialect<mlir::BuiltinDialect>();
		context.loadDialect<hmir::HemeraDialect>();
		mlir::OpBuilder builder(&context);
		mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
		auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

		const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_package_named";
		std::filesystem::create_directories(output_folder);
		hemera::Options options;
		options.input = std::filesystem::canonical(scenario("build_package") / "build");
		options.output_name = (output_folder / "build").string();
		options.settings = { { "output", (output_folder / "app").string() }, { "answer", "42" } };
		options.build_extent = hemera::BuildExtent::CHECK;
		options.only_targets = { known ? "app" : "no_such_target" };

		hemera::disable_reporting_printing();
		hemera::kick_off_processing(program_info.get(), &options);
		ASSERT_EQ(hemera::error_count(), 0);
		hemera::Allocator<> alloc;
		EXPECT_EQ(known, hemera::build_targets(program_info.get(), options, alloc));
		if (known) {
			EXPECT_EQ(hemera::error_count(), 0);
		}
		else {
			ASSERT_EQ(hemera::error_list()->size(), 1u);
			EXPECT_EQ(hemera::error_list()->front(), hemera::ErrorCode::E4047);
		}
		hemera::enable_reporting_printing();

		hemera::reset_build_registry();
		module.erase();
	}
}

// The diagnostics a check of the package in folder reports, with their fixes.
static std::vector<hemera::Diagnostic> checked_diagnostics(const std::filesystem::path& folder) {
	hemera::reset_reporting_storage();
	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "fixed");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);
	hemera::Options options;
	options.input = std::filesystem::canonical(folder);
	options.output_name = (folder / "fixed").string();
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.build_extent = hemera::BuildExtent::CHECK;
	hemera::kick_off_processing(program_info.get(), &options);
	if (hemera::error_count() == 0) {
		hemera::finish_program(&options, program_info.get(), module);
	}
	std::vector<hemera::Diagnostic> found = hemera::diagnostics();
	module.erase();
	return found;
}

/*
 * A copy of the fixes scenario called name, checked, its first error's fix whose title starts with title applied to its
 * file, and checked again: the errors before, the fix's title, and the errors after, as codes and messages.
 */
struct Fixed {
	std::vector<std::string> before;
	std::vector<std::string> titles;
	std::string applied;
	std::vector<std::string> after;
	std::string text;
};

static Fixed fixed(std::string_view name, std::string_view title) {
	// A folder of its own each time, as a file's documentation is checked once a process
	static int made = 0;
	const std::filesystem::path folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "fixes" / std::format("{}_{}", name, ++made);
	std::filesystem::remove_all(folder);
	std::filesystem::create_directories(folder);
	std::filesystem::copy_file(scenario("fixes") / name / "main.hsc", folder / "main.hsc");
	const auto errors = [](const std::vector<hemera::Diagnostic>& found) {
		std::vector<std::string> made;
		for (const hemera::Diagnostic& diagnostic : found) {
			if (hemera::Severity::ERROR == diagnostic.severity) {
				made.push_back(diagnostic.code + " " + diagnostic.message);
			}
		}
		return made;
	};
	Fixed result;
	const std::vector<hemera::Diagnostic> first = checked_diagnostics(folder);
	result.before = errors(first);
	for (const hemera::Diagnostic& diagnostic : first) {
		if (hemera::Severity::ERROR != diagnostic.severity || !result.applied.empty()) {
			continue;
		}
		for (const hemera::DiagnosticFix& fix : diagnostic.fixes) {
			result.titles.push_back(fix.title);
		}
		for (const hemera::DiagnosticFix& fix : diagnostic.fixes) {
			if (!fix.title.starts_with(title) || !result.applied.empty()) {
				continue;
			}
			// Its edits, from the last, so the offsets of those before stay right
			std::string text = read_file(diagnostic.file);
			std::vector<hemera::DiagnosticEdit> edits = fix.edits;
			std::sort(edits.begin(), edits.end(), [](const auto& a, const auto& b) { return a.offset > b.offset; });
			for (const hemera::DiagnosticEdit& edit : edits) {
				text.replace(edit.offset, edit.length, edit.text);
			}
			std::ofstream(diagnostic.file, std::ios::binary) << text;
			result.applied = fix.title;
			result.text = text;
		}
	}
	result.after = errors(checked_diagnostics(folder));
	return result;
}

// A match's missing arms, one for each, or case _; either, applied, leaves the program checking.
TEST(Fixes, AddAMatchsMissingArms) {
	StringCacheGuard string_cache;
	const Fixed arms = fixed("match", "Add the missing cases");
	ASSERT_EQ(1u, arms.before.size());
	EXPECT_TRUE(arms.before[0].starts_with("E4026")) << arms.before[0];
	EXPECT_EQ((std::vector<std::string>{ "Add the missing cases", "Add case _" }), arms.titles);
	EXPECT_TRUE(arms.after.empty()) << arms.after.front();
	EXPECT_NE(std::string::npos, arms.text.find("        case .Green => {}\n        case .Blue => {}\n    }")) << arms.text;
	const Fixed rest = fixed("match", "Add case _");
	EXPECT_TRUE(rest.after.empty()) << rest.after.front();
}

// A @param naming no parameter: renamed to the one without a @param, or removed with its line.
TEST(Fixes, ChangeOrRemoveAParamTag) {
	StringCacheGuard string_cache;
	const Fixed renamed = fixed("param", "Change to @param value");
	ASSERT_FALSE(renamed.before.empty());
	EXPECT_TRUE(renamed.before[0].starts_with("E4041")) << renamed.before[0];
	EXPECT_EQ((std::vector<std::string>{ "Change to @param value", "Remove @param valu" }), renamed.titles);
	EXPECT_TRUE(renamed.after.empty()) << renamed.after.front();
	const Fixed removed = fixed("param", "Remove @param valu");
	EXPECT_EQ(std::string::npos, removed.text.find(" * @param")) << removed.text;
	EXPECT_NE(std::string::npos, removed.text.find(" *\n * @return Twice it.")) << removed.text;
}

// A package's name used without an import: imported from std, after base's import, as the style rules sort them.
TEST(Fixes, ImportAPackageUsedByName) {
	StringCacheGuard string_cache;
	const Fixed imported = fixed("import", "Import math");
	ASSERT_FALSE(imported.before.empty());
	EXPECT_TRUE(imported.before[0].starts_with("E4008")) << imported.before[0];
	EXPECT_EQ("Import math from \"std:math\"", imported.applied);
	EXPECT_TRUE(imported.after.empty()) << imported.after.front();
	EXPECT_NE(std::string::npos, imported.text.find("import runtime from \"base:runtime\"\nimport math from \"std:math\"\n")) << imported.text;
}

// A misspelled local and field: changed to the name spelled almost the same, which leaves it checking.
TEST(Fixes, ChangeANameToOneSpelledAlike) {
	StringCacheGuard string_cache;
	const Fixed field = fixed("spelling", "Change to width");
	ASSERT_FALSE(field.before.empty());
	EXPECT_EQ("Change to width", field.applied);
	const Fixed local = fixed("spelling", "Change to total");
	EXPECT_EQ("Change to total", local.applied);
}

// The warnings a program reports through generating it (extent COMPILE), or through what a check reaches (CHECK), sorted.
static std::vector<std::string> reached_warnings(std::string_view name, hemera::BuildExtent extent, size_t& functions) {
	hemera::reset_reporting_storage();
	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "reached");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);
	const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "check_reaches";
	std::filesystem::create_directories(output_folder);
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario(name));
	options.output_name = (output_folder / "reached").string();
	options.build_extent = extent;
	hemera::kick_off_processing(program_info.get(), &options);
	EXPECT_EQ(hemera::error_count(), 0);
	EXPECT_TRUE(hemera::finish_program(&options, program_info.get(), module));
	EXPECT_EQ(hemera::error_count(), 0);
	std::vector<std::string> warnings;
	for (const hemera::Diagnostic& diagnostic : hemera::diagnostics()) {
		warnings.push_back(diagnostic.message.substr(diagnostic.message.find(". ") + 2));
	}
	std::sort(warnings.begin(), warnings.end());
	functions = static_cast<size_t>(std::distance(module.getBody()->begin(), module.getBody()->end()));
	module.erase();
	return warnings;
}

/*
 * hemera --check on a program: what generating would run at compile time, it runs, constants and #run in functions,
 * through what it reaches, and nothing generating wouldn't; but it generates nothing.
 */
TEST(Build, ChecksReachWhatGeneratingWould)
{
	StringCacheGuard string_cache;
	size_t generated = 0;
	size_t checked = 0;
	const std::vector<std::string> generating = reached_warnings("check_reaches", hemera::BuildExtent::COMPILE, generated);
	const std::vector<std::string> checking = reached_warnings("check_reaches", hemera::BuildExtent::CHECK, checked);
	const std::vector<std::string> expected{
		"LIMIT was worked out",
		"a #run expression ran",
		"handled was reached through HANDLER",
		"helper was reached",
	};
	EXPECT_EQ(generating, expected);
	EXPECT_EQ(checking, generating);
	EXPECT_GT(generated, 0u);
	EXPECT_EQ(checked, 0u) << "a check generates nothing";
}

// hemera --check on a program: reached as generating would, so a #run statement in a function runs, but nothing written.
TEST(Build, ChecksProgramsThroughGeneration)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;

	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "checked");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "check_runs_statements";
	std::filesystem::remove_all(output_folder);
	std::filesystem::create_directories(output_folder);
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("check_runs_statements"));
	options.output_name = (output_folder / "checked").string();
	options.build_extent = hemera::BuildExtent::CHECK;

	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0) << "first error: " << static_cast<int>(hemera::error_list()->front());
	EXPECT_TRUE(hemera::diagnostics().empty()) << "the #run statement waits for main to be generated";
	EXPECT_TRUE(hemera::finish_program(&options, program_info.get(), module));
	EXPECT_EQ(hemera::error_count(), 0);
	const std::vector<hemera::Diagnostic> found = hemera::diagnostics();
	ASSERT_EQ(found.size(), 1u);
	EXPECT_TRUE(found[0].message.ends_with(". ran as main was generated")) << found[0].message;
	EXPECT_TRUE(std::filesystem::is_empty(output_folder)) << "a check writes nothing";

	module.erase();
}

// What the compiler wrote when run as a program, to standard output and standard error, and its exit code.
struct CompilerRun {
	std::string output;
	std::string error;
	int exit_code = 0;
};

// The compiler run as a program with arguments, its output kept in a folder of the test's own, named name.
static CompilerRun run_compiler(std::string_view name, std::string_view arguments) {
	const std::filesystem::path folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / name;
	std::filesystem::create_directories(folder);
	const std::filesystem::path output_file = folder / "output.txt";
	const std::filesystem::path error_file = folder / "error.txt";
	CompilerRun run;
	// On Windows, cmd takes off the outermost quotes
	run.exit_code = std::system(std::format("\"\"{}\" {} > \"{}\" 2> \"{}\"\"", HEMERA_COMPILER, arguments, output_file.string(),
		error_file.string()).c_str());
	run.output = read_file(output_file);
	run.error = read_file(error_file);
	return run;
}

/*
 * base/builtin's helpers and runtime's everyday names, used without an import, at run time and at compile time; the
 * package's own max wins over the builtin, which base.max still reaches.
 */
TEST(Hosted, UsesBuiltinHelpers)
{
	run_hosted("builtin_helpers", hemera::TargetStackCheck::Off, 42);
	// Again in the same process, as the language server compiles: runtime's names still found after the first purge
	run_hosted("builtin_helpers", hemera::TargetStackCheck::Off, 42);
}

/*
 * docs/types.md and docs/operators.md: a generic bound through ptr[mut (mut T[])], another package's type with
 * dimensions as a literal's elements, a function's constant as an array's count, ptr[mut T]? as ptr[T]?, .{} clearing
 * a fixed array, match on a cast, an array literal of optional pointers, and or_else with a block that leaves.
 */
TEST(Hosted, CompilesLiteralAndUnwrapForms)
{
	run_hosted("literal_and_unwrap_forms", hemera::TargetStackCheck::Off, 42);
}

// docs/types.md, Characters: a character constant is a u8 where one is wanted, a char where nothing else decides
TEST(Hosted, ConvertsCharactersToBytes)
{
	run_hosted("character_bytes", hemera::TargetStackCheck::Off, 42);
}

// #if on a compile-time value in a generic's body, with == too: each instance takes the branch its value picks.
TEST(Hosted, BranchesOnCompileTimeValues)
{
	run_hosted("compile_time_branches", hemera::TargetStackCheck::Off, 42);
}

/*
 * #if on constants worked out from compiler.current_build_options, in a program built with debug info and unoptimized:
 * the branches, and the constants read elsewhere, have the program's options.
 */
TEST(Hosted, BranchesOnBuildOptions)
{
	run_hosted("build_options_in_branches", hemera::TargetStackCheck::Off, 42, "", true, false, false, {}, false, "", "", false, "",
		true);
}

// base/intrinsics' generic atomics and volatile accesses do what their named forms do, ordered as given or by default.
TEST(Hosted, UsesGenericAtomics)
{
	run_hosted("generic_atomics", hemera::TargetStackCheck::Off, 42);
}

/*
 * A division whose divisor the bounds prover proves at least 1 has no check for 0, and one it can't prove keeps it: in
 * the unoptimized IR, where nothing's folded away, only unproven has the failing path, ending in unreachable. Each
 * still gives what it should, 42 in all.
 */
TEST(Hosted, LeavesOutProvenDivisionChecks)
{
	run_hosted("proven_divisors", hemera::TargetStackCheck::Off, 42);
	const std::filesystem::path output = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "proven_divisors_ir" / "proven_divisors";
	const CompilerRun run = run_compiler("proven_divisors_ir", std::format("-O0 -S -o \"{}\" \"{}\"", output.string(),
		std::filesystem::canonical(scenario("proven_divisors")).string()));
	ASSERT_EQ(run.exit_code, 0) << run.error;
	const std::string ir = read_file(std::format("{}.ll", output.string()));
	auto body_of = [&](std::string_view name) {
		// Its definition's line, not a call's
		size_t start = ir.find(std::format("@proven_divisors.{}(", name));
		while (start != std::string::npos && ir.compare(ir.rfind('\n', start) + 1, 7, "define ") != 0) {
			start = ir.find(std::format("@proven_divisors.{}(", name), start + 1);
		}
		const size_t end = start == std::string::npos ? std::string::npos : ir.find("\n}", start);
		return end == std::string::npos ? std::string() : ir.substr(start, end - start);
	};
	for (std::string_view name : { "positive_int", "nonzero_u32", "after_return", "over_range" }) {
		const std::string body = body_of(name);
		EXPECT_FALSE(body.empty()) << name;
		EXPECT_EQ(body.find("unreachable"), std::string::npos) << name << ":\n" << body;
	}
	const std::string unproven = body_of("unproven");
	EXPECT_NE(unproven.find("unreachable"), std::string::npos) << unproven;
}

// A function's definition in IR, from its name to its closing brace: its signature's line, not a call's.
static std::string ir_function(const std::string& ir, std::string_view name) {
	const std::string symbol = std::format("@{}(", name);
	size_t start = ir.find(symbol);
	while (start != std::string::npos && ir.compare(ir.rfind('\n', start) + 1, 7, "define ") != 0) {
		start = ir.find(symbol, start + 1);
	}
	if (start == std::string::npos) {
		return std::string();
	}
	start = ir.rfind('\n', start) + 1;
	const size_t end = ir.find("\n}", start);
	return end == std::string::npos ? std::string() : ir.substr(start, end - start);
}

// A scenario's unoptimized IR, from hemera -O0 -S and more arguments, in a folder of the test's own, named name.
static std::string unoptimized_ir(std::string_view name, std::string_view scenario_name, std::string_view more = "") {
	const std::filesystem::path output = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / name / scenario_name;
	const CompilerRun run = run_compiler(name, std::format("-O0 -S {} -o \"{}\" \"{}\"", more, output.string(),
		std::filesystem::canonical(scenario(scenario_name)).string()));
	EXPECT_EQ(run.exit_code, 0) << run.error;
	return read_file(std::format("{}.ll", output.string()));
}

/*
 * docs/calling_convention.md, Large Values: Results and optionals of 16 bytes or less built, returned, unwrapped,
 * matched, compared, nested, made by generics and as constants. In the IR, each is carried as pieces of 8 bytes, the
 * last smaller, a pointer's piece a ptr and a double's a double, never a tag and an array of bytes, which LLVM split
 * into one value a byte and returned through memory.
 */
TEST(Hosted, CarriesSmallUnionsInPieces)
{
	run_hosted("unions_in_registers", hemera::TargetStackCheck::Off, 0, "", false, false, false, {}, true);
	const std::string ir = unoptimized_ir("unions_in_registers_ir", "unions_in_registers", "--test");
	const std::vector<std::pair<std::string_view, std::string_view>> returns{
		{ "pick_ptr", "<{ i64, ptr }>" },
		{ "pick_int", "<{ i64, i64 }>" },
		{ "pick_float", "<{ i64, double }>" },
		{ "pick_pair", "<{ i64, i32 }>" },
		{ "maybe_int", "<{ i64, i64 }>" },
		{ "maybe_byte", "<{ i16 }>" },
		{ "maybe_u32", "<{ i64 }>" },
	};
	for (const auto& [name, type] : returns) {
		const std::string body = ir_function(ir, std::format("unions_in_registers.{}", name));
		ASSERT_FALSE(body.empty()) << name;
		const std::string signature = body.substr(0, body.find('\n'));
		EXPECT_NE(signature.find(std::format("{} @unions_in_registers.{}(", type, name)), std::string::npos) << signature;
		EXPECT_EQ(body.find(" x i8]"), std::string::npos) << body;
	}
}

/*
 * docs/calling_convention.md, Large Values: a #caller_location the caller fills in is passed as the address of a
 * constant, not built in the caller's frame, so the small checked helper calling the function that takes it has no
 * slot for it, and a call costs one instruction more than one without it.
 */
TEST(Hosted, PassesLocationsAsConstants)
{
	run_hosted("inlined_checks", hemera::TargetStackCheck::Off, 42);
	const std::string ir = unoptimized_ir("inlined_checks_ir", "inlined_checks");
	const std::string body = ir_function(ir, "inlined_checks.slot_of");
	ASSERT_FALSE(body.empty());
	EXPECT_NE(body.find("@location."), std::string::npos) << body;
	EXPECT_EQ(body.find("alloca <{ <{ i64, ptr }>, <{ i64, ptr }>"), std::string::npos) << body;
	EXPECT_EQ(body.find("insertvalue"), std::string::npos) << body;
}

/*
 * intrinsics.likely, unlikely and expect (docs/control_flow.md, Likely and Unlikely Branches) give back their
 * conditions, at compile time and run time, optimized or not. In the IR LLVM is given, unoptimized or for -O2, each is
 * an llvm.expect of the condition and a constant, and an if branches on its result: what LLVM's optimizer makes into
 * branch weights. hemera -S writes the IR before LLVM optimizes it, so the weights themselves aren't seen here.
 */
TEST(Hosted, HintsBranches)
{
	run_hosted("branch_hints", hemera::TargetStackCheck::Off, 42);
	run_hosted("branch_hints", hemera::TargetStackCheck::Off, 42, "", false, false, false, {}, false, "", "", false, "", true);
	for (const std::string_view level : { "-O0", "-O2" }) {
		const std::string name = std::format("branch_hints_ir{}", level);
		const std::filesystem::path output = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / name / "branch_hints";
		const CompilerRun run = run_compiler(name, std::format("{} -S -o \"{}\" \"{}\"", level, output.string(),
			std::filesystem::canonical(scenario("branch_hints")).string()));
		ASSERT_EQ(run.exit_code, 0) << run.error;
		const std::string ir = read_file(std::format("{}.ll", output.string()));
		const std::string hooked = ir_function(ir, "branch_hints.hooked");
		ASSERT_FALSE(hooked.empty()) << level;
		const size_t expect = hooked.find("@llvm.expect.i1(i1 ");
		ASSERT_NE(expect, std::string::npos) << level << ":\n" << hooked;
		EXPECT_NE(hooked.find(", i1 false)", expect), std::string::npos) << level << ":\n" << hooked;
		// The branch is on the call's result, as in "%4 = call i1 @llvm.expect.i1(i1 %3, i1 false)" and "br i1 %4, ..."
		const size_t named = hooked.rfind('%', expect);
		const std::string result = hooked.substr(named, hooked.find(" = ", named) - named);
		EXPECT_NE(hooked.find(std::format("br i1 {},", result)), std::string::npos) << level << ":\n" << hooked;
		const std::string cases = ir_function(ir, "branch_hints.cases");
		EXPECT_NE(cases.find("@llvm.expect.i1(i1 %"), std::string::npos) << level << ":\n" << cases;
		EXPECT_NE(cases.find(", i1 true)"), std::string::npos) << level << ":\n" << cases;
	}
}

// Text's lines, without their line ends.
static std::vector<std::string> lines_of(const std::string& text) {
	std::vector<std::string> lines;
	std::istringstream stream(text);
	for (std::string line; std::getline(stream, line);) {
		if (!line.empty() && line.back() == '\r') {
			line.pop_back();
		}
		lines.push_back(line);
	}
	return lines;
}

// hemera --serve's answers to a file of requests, one a line, each request's lines, the done line last.
static std::vector<std::vector<std::string>> serve_requests(std::string_view name, const std::vector<std::string>& requests) {
	const std::filesystem::path folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / name;
	std::filesystem::create_directories(folder);
	const std::filesystem::path input = folder / "requests.txt";
	{
		std::ofstream file(input, std::ios::binary);
		for (const std::string& request : requests) {
			file << request << "\n";
		}
	}
	const CompilerRun run = run_compiler(name, std::format("--serve < \"{}\"", input.string()));
	std::vector<std::vector<std::string>> answers(1);
	for (const std::string& line : lines_of(run.output)) {
		answers.back().push_back(line);
		if (line.find("\"done\"") != std::string::npos) {
			answers.emplace_back();
		}
	}
	answers.pop_back();
	return answers;
}

// A request for a check of folder, with more arguments before it, as JSON.
static std::string check_request(const std::filesystem::path& folder, const std::vector<std::string>& more = {}) {
	std::string arguments = "\"--check\"";
	for (const std::string& argument : more) {
		arguments += ",\"" + argument + "\"";
	}
	std::string path = folder.generic_string();
	return std::format("{{\"arguments\":[{},\"{}\"]}}", arguments, path);
}

// A folder of the test's own with a program of one file, main.hsc, written with text.
static std::filesystem::path program_of(std::string_view name, const std::string& text) {
	const std::filesystem::path folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / name / "main";
	std::filesystem::remove_all(folder);
	std::filesystem::create_directories(folder);
	std::ofstream file(folder / "main.hsc", std::ios::binary);
	file << text;
	return std::filesystem::canonical(folder);
}

/*
 * An error in inserted code is reported where its quote is written, and, with --diagnostics=json, each #insert that put
 * it there is given as inserted, the first first, besides the note in the message.
 */
TEST(Diagnostics, AnErrorInInsertedCodeSaysWhereItWasInserted)
{
	const std::filesystem::path folder = program_of("inserted_error",
		"package main\n"
		"\n"
		"import compiler from \"base:compiler\"\n"
		"\n"
		"broken :: fn() -> compiler.Code {\n"
		"    return #code {\n"
		"        value : int = \"not a number\"\n"
		"    }\n"
		"}\n"
		"\n"
		"main :: fn() -> int {\n"
		"    #insert broken()\n"
		"    return 0\n"
		"}\n");
	const CompilerRun run = run_compiler("inserted_error", std::format("--check --diagnostics=json \"{}\"", folder.generic_string()));

	std::string found;
	for (const std::string& line : lines_of(run.output)) {
		if (line.find("\"inserted\"") != std::string::npos) {
			found = line;
		}
	}
	ASSERT_FALSE(found.empty()) << run.output << run.error;
	EXPECT_NE(found.find("main.hsc\",\"line\":7,"), std::string::npos) << found;
	EXPECT_NE(found.find(std::format("\"inserted\":[{{\"file\":\"{}\",\"line\":12,\"column\":4}}]",
		(folder / "main.hsc").generic_string())), std::string::npos) << found;
}

/*
 * The name index has what inserted code declares, at the #insert that put it in the program, with its name as text:
 * a function, a struct and its fields, and a function whose name compile-time code made; a use of each lands there,
 * and where a name is written in the quote is given too.
 */
TEST(Build, IndexesWhatInsertedCodeDeclares)
{
	const std::string text =
		"package main\n"
		"\n"
		"import compiler from \"base:compiler\"\n"
		"\n"
		"LIMIT :: 1\n"
		"\n"
		"made :: fn() -> compiler.Code {\n"
		"    return #code {\n"
		"        helper :: fn() -> int {\n"
		"            return LIMIT\n"
		"        }\n"
		"        Pair :: struct {\n"
		"            left : int,\n"
		"            right : int,\n"
		"        }\n"
		"    }\n"
		"}\n"
		"\n"
		"named :: fn() -> compiler.Code {\n"
		"    return #code {\n"
		"        #insert compiler.name(\"gen\", \"erated\") :: fn() -> int {\n"
		"            return 2\n"
		"        }\n"
		"    }\n"
		"}\n"
		"\n"
		"limit #macro :: fn() -> compiler.Code {\n"
		"    return #code(LIMIT + 1)\n"
		"}\n"
		"\n"
		"#insert made()\n"
		"#insert named()\n"
		"\n"
		"main :: fn() -> int {\n"
		"    pair := Pair.{ left = 1, right = 2 }\n"
		"    return helper() + generated() + pair.left + limit!()\n"
		"}\n";
	const std::filesystem::path folder = program_of("inserted_index", text);
	const std::filesystem::path index_file = folder.parent_path() / "index.json";
	const CompilerRun run = run_compiler("inserted_index", std::format("--check --index=\"{}\" \"{}\"", index_file.generic_string(),
		folder.generic_string()));
	ASSERT_EQ(run.exit_code, 0) << run.output << run.error;
	const std::string json = read_file(index_file);
	llvm::Expected<llvm::json::Value> parsed = llvm::json::parse(json);
	ASSERT_TRUE(static_cast<bool>(parsed)) << json;
	const llvm::json::Object& root = *parsed->getAsObject();
	const llvm::json::Array& declarations = *root.getArray("declarations");
	const llvm::json::Array& uses = *root.getArray("uses");

	// Each declaration with text, by its text: where it's indexed, and its kind
	const size_t made_at = text.find("#insert made()");
	const size_t named_at = text.find("#insert named()");
	std::map<std::string, std::pair<int64_t, std::string>> inserted;
	std::map<std::string, size_t> numbers;
	for (size_t i = 0; i < declarations.size(); ++i) {
		const llvm::json::Object& declaration = *declarations[i].getAsObject();
		if (const std::optional<llvm::StringRef> name = declaration.getString("text")) {
			inserted[name->str()] = { *(*declaration.getArray("name"))[0].getAsInteger(), declaration.getString("kind")->str() };
			numbers[name->str()] = i;
			EXPECT_EQ(name->str() == "generated", declaration.get("written") == nullptr) << name->str();
		}
	}
	EXPECT_EQ(inserted["helper"], std::make_pair(static_cast<int64_t>(made_at), std::string("function")));
	EXPECT_EQ(inserted["Pair"], std::make_pair(static_cast<int64_t>(made_at), std::string("type")));
	EXPECT_EQ(inserted["left"], std::make_pair(static_cast<int64_t>(made_at), std::string("field")));
	EXPECT_EQ(inserted["right"], std::make_pair(static_cast<int64_t>(made_at), std::string("field")));
	EXPECT_EQ(inserted["generated"], std::make_pair(static_cast<int64_t>(named_at), std::string("function")));

	// Uses in main land on them
	std::map<int64_t, size_t> used;
	for (const llvm::json::Value& use : uses) {
		used[*(*use.getAsArray())[1].getAsInteger()] = static_cast<size_t>(*(*use.getAsArray())[3].getAsInteger());
	}
	const size_t main_at = text.find("main :: fn");
	EXPECT_EQ(used[static_cast<int64_t>(text.find("helper()", main_at))], numbers["helper"]);
	EXPECT_EQ(used[static_cast<int64_t>(text.find("generated()", main_at))], numbers["generated"]);
	EXPECT_EQ(used[static_cast<int64_t>(text.find("Pair.{", main_at))], numbers["Pair"]);
	EXPECT_EQ(used[static_cast<int64_t>(text.find("left + limit", main_at))], numbers["left"]);
	// A use in the quote, where it's written, of the constant it names where it's inserted
	const size_t limit_use = text.find("return LIMIT") + std::string_view("return ").size();
	ASSERT_TRUE(used.contains(static_cast<int64_t>(limit_use)));
	const llvm::json::Object& limit = *declarations[used[static_cast<int64_t>(limit_use)]].getAsObject();
	EXPECT_EQ(*(*limit.getArray("name"))[0].getAsInteger(), static_cast<int64_t>(text.find("LIMIT ::")));
	// And in a macro's, the same way: a macro call is an #insert
	const size_t macro_use = text.find("LIMIT + 1");
	ASSERT_TRUE(used.contains(static_cast<int64_t>(macro_use)));
	EXPECT_EQ(used[static_cast<int64_t>(macro_use)], used[static_cast<int64_t>(limit_use)]);
}

/*
 * hemera --serve keeps a build package's state between checks: the same check again reuses it, as does one whose
 * target changed, but one whose build package changed asks to be restarted.
 */
TEST(Serve, KeepsABuildPackageWhileItsTheSame)
{
	const std::filesystem::path build = std::filesystem::canonical(scenario("build_package") / "build");
	const std::filesystem::path app = std::filesystem::canonical(scenario("build_package") / "app" / "app.hsc");
	const std::filesystem::path folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "serve_build";
	std::filesystem::create_directories(folder);
	const std::filesystem::path app_changed = folder / "app.hsc";
	const std::filesystem::path build_changed = folder / "build.hsc";
	{
		std::ofstream file(app_changed, std::ios::binary);
		file << read_file(app) << "\nadded :: fn() -> int {\n    return 1\n}\n";
	}
	{
		std::ofstream file(build_changed, std::ios::binary);
		file << read_file(build / "build.hsc") << "\n// changed\n";
	}
	const std::string output = std::format("--setting=output={},answer=42", (folder / "app").generic_string());
	const auto answers = serve_requests("serve_build", {
		check_request(build, { output }),
		check_request(build, { output }),
		check_request(build, { output, std::format("--overlay={}={}", app.generic_string(), app_changed.generic_string()) }),
		check_request(build, { output, std::format("--overlay={}={}", (build / "build.hsc").generic_string(), build_changed.generic_string()) }),
	});

	ASSERT_EQ(answers.size(), 4u);
	for (size_t i = 0; i < 3; ++i) {
		EXPECT_EQ(answers[i].back(), "{\"done\":true,\"exit\":0,\"restart\":false}") << i;
		// The build's check's warning, kept and reported again, and its target's check's
		EXPECT_EQ(answers[i].size(), 2u) << i;
	}
	EXPECT_EQ(answers[3].back(), "{\"done\":false,\"restart\":true}");
}

// hemera --serve keeps nothing of a program that isn't a build package: a second check asks to be restarted.
TEST(Serve, RestartsForAnotherProgram)
{
	const std::filesystem::path program = std::filesystem::canonical(scenario("check_runs_statements"));
	const auto answers = serve_requests("serve_program", { check_request(program), check_request(program) });

	ASSERT_EQ(answers.size(), 2u);
	EXPECT_EQ(answers[0].back(), "{\"done\":true,\"exit\":0,\"restart\":false}");
	EXPECT_EQ(answers[1].back(), "{\"done\":false,\"restart\":true}");
}

/*
 * hemera --serve keeps a build package whose loaded package has errors for a while: each check reports them and checks
 * no targets, as a fresh check would, and once they're gone, the build's targets are checked again, without a restart.
 */
TEST(Serve, KeepsABuildPackageWhileAPackageItLoadedHasErrors)
{
	const std::filesystem::path build = std::filesystem::canonical(scenario("build_discovery") / "build");
	const std::filesystem::path alpha = std::filesystem::canonical(scenario("build_discovery") / "programs" / "alpha" / "alpha.hsc");
	const std::filesystem::path folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "serve_loaded_errors";
	std::filesystem::create_directories(folder);
	const std::filesystem::path broken = folder / "broken.hsc";
	const std::filesystem::path added = folder / "added.hsc";
	{
		std::ofstream file(broken, std::ios::binary);
		file << read_file(alpha) << "\nbroken :: fn() -> int {\n    return \"not a number\"\n}\n";
	}
	{
		std::ofstream file(added, std::ios::binary);
		file << read_file(alpha) << "\nadded :: fn() -> int {\n    return 1\n}\n";
	}
	const std::string output = std::format("--setting=output={}", (folder / "alpha").generic_string());
	const std::string broken_overlay = std::format("--overlay={}={}", alpha.generic_string(), broken.generic_string());
	const std::string added_overlay = std::format("--overlay={}={}", alpha.generic_string(), added.generic_string());
	const auto answers = serve_requests("serve_loaded_errors", {
		check_request(build, { output }),
		check_request(build, { output, broken_overlay }),
		check_request(build, { output, broken_overlay }),
		// As it was when the build was checked, but the package loaded now has errors: it's checked again
		check_request(build, { output }),
		check_request(build, { output, broken_overlay }),
		check_request(build, { output, added_overlay }),
	});

	ASSERT_EQ(answers.size(), 6u);
	const auto reports_error_in_alpha = [&](const std::vector<std::string>& lines) {
		return std::any_of(lines.begin(), lines.end(), [](const std::string& line) {
			return line.find("alpha.hsc") != std::string::npos && line.find("error") != std::string::npos;
		});
	};
	for (size_t i : { 0u, 3u, 5u }) {
		EXPECT_EQ(answers[i].back(), "{\"done\":true,\"exit\":0,\"restart\":false}") << i;
		EXPECT_FALSE(reports_error_in_alpha(answers[i])) << i;
	}
	for (size_t i : { 1u, 2u, 4u }) {
		EXPECT_EQ(answers[i].back(), "{\"done\":true,\"exit\":-1,\"restart\":false}") << i;
		EXPECT_TRUE(reports_error_in_alpha(answers[i])) << i;
	}
}

/*
 * What a program's compile-time memory gets after a mark goes when it's released, as hemera --serve does with the
 * build's after each check: the descriptors made since, and the memory, which is given out again from the same place.
 */
TEST(Serve, ReleasesWhatTheBuildsMemoryGotInACheck)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;
	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "released");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);
	const std::filesystem::path folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "serve_released";
	std::filesystem::create_directories(folder);
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("check_runs_statements"));
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.output_name = (folder / "released").string();
	options.build_extent = hemera::BuildExtent::CHECK;
	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0);

	hemera::CompileTimeData& data = hemera::compile_time_data(program_info.get());
	const hemera::TypeInfoStruct* described = data.compiler_struct("ProgramInfo");
	ASSERT_NE(described, nullptr);
	const size_t before = data.described_types().size();
	const hemera::CompileTimeData::Mark mark = data.mark();
	uint8_t* first = data.allocate(64, 8);
	ASSERT_NE(data.descriptor(described), nullptr);
	EXPECT_GT(data.described_types().size(), before);
	data.release(mark);
	EXPECT_EQ(data.described_types().size(), before);

	// The same memory again, and the descriptor made again when asked for
	const hemera::CompileTimeData::Mark again = data.mark();
	EXPECT_EQ(data.allocate(64, 8), first);
	EXPECT_NE(data.descriptor(described), nullptr);
	EXPECT_GT(data.described_types().size(), before);
	data.release(again);
}

#ifdef _WIN32
/*
 * hemera --diagnostics=json: standard output holds the diagnostics as JSON, a line each, and nothing else; what
 * compile-time code prints, through base and through C's stdio, goes to standard error.
 */
TEST(Diagnostics, JsonAloneOnStandardOutput)
{
	const std::filesystem::path folder = std::filesystem::canonical(scenario("json_diagnostics"));
	const CompilerRun run = run_compiler("json_diagnostics", std::format("--check --diagnostics=json \"{}\"", folder.string()));
	EXPECT_EQ(run.exit_code, 0) << run.error;
	const std::vector<std::string> lines = lines_of(run.output);
	ASSERT_EQ(lines.size(), 1u) << run.output;
	EXPECT_TRUE(lines[0].starts_with(std::format(R"({{"severity":"warning","code":"hemera:W4001","file":"{}/)", folder.generic_string()))) << lines[0];
	EXPECT_TRUE(lines[0].ends_with(R"(json_diagnostics/main.hsc","line":20,"column":28,"message":"Compile-time code warned. a \"quoted\" warning"})"))
		<< lines[0];
	EXPECT_NE(run.error.find("printed through base"), std::string::npos) << run.error;
	EXPECT_NE(run.error.find("printed through C"), std::string::npos) << run.error;
}

// hemera --overlay=path=file: file's bytes are read in place of path's, and reported as path.
TEST(Diagnostics, OverlaysAreReadInPlaceOfTheirFiles)
{
	const std::filesystem::path folder = std::filesystem::canonical(scenario("json_diagnostics"));
	const std::filesystem::path overlay = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "overlay_main.hsc";
	{
		std::ofstream file(overlay, std::ios::binary);
		file << "package main\n\nmain :: fn() -> int {\n    return \"not a number\"\n}\n";
	}
	// Written with \ and in another case, as an editor might: it's the same file
	std::string replaced = (folder / "main.hsc").string();
	std::replace(replaced.begin(), replaced.end(), '/', '\\');
	replaced[0] = static_cast<char>(replaced[0] >= 'a' && replaced[0] <= 'z' ? replaced[0] - 'a' + 'A' : replaced[0] - 'A' + 'a');
	const CompilerRun run = run_compiler("json_diagnostics_overlaid", std::format("--check --diagnostics=json --overlay=\"{}={}\" \"{}\"",
		replaced, overlay.string(), folder.string()));
	EXPECT_NE(run.exit_code, 0);
	const std::vector<std::string> lines = lines_of(run.output);
	ASSERT_FALSE(lines.empty()) << run.error;
	for (const std::string& line : lines) {
		EXPECT_TRUE(line.starts_with(R"({"severity":"error","code":"hemera:E)")) << line;
		EXPECT_NE(line.find(R"(json_diagnostics/main.hsc","line":4,)"), std::string::npos) << line;
	}
	EXPECT_EQ(run.error.find("printed through"), std::string::npos) << "main.hsc's own code didn't run";
}
#endif

// A typed library built from the package in sources to output_name, for Windows, in the caller's string cache: whether it built.
static bool build_typed_library(const std::filesystem::path& sources, const std::string& output_name)
{
	hemera::reset_reporting_storage();
	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "library");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);
	hemera::Options options;
	options.input = std::filesystem::canonical(sources);
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.output_name = output_name;
	options.stack_check = hemera::TargetStackCheck::Off;
	options.typed_library = true;
	options.startup_code = false;
	options.relocation_model = hemera::TargetRelocationModel::PositionIndependent;
	const std::string object_file = std::format("{}.o", output_name);
	hemera::kick_off_processing(program_info.get(), &options);
	if (hemera::error_count() != 0 || !hemera::generate_program(program_info.get(), options, module)) {
		return false;
	}
	llvm::LLVMContext llvm_context;
	std::unique_ptr<llvm::Module> lowered = hemera::lower_to_llvm(module, llvm_context, options);
	if (lowered == nullptr) {
		return false;
	}
	hemera::BackendLLVM backend;
	const bool built = backend.initialize(options) && backend.generate_object_file(options, *lowered, object_file);
	if (built) {
		backend.link(options, object_file);
	}
	backend.destroy();
	module.erase();
	return built && hemera::error_count() == 0;
}

/*
 * docs/compilation.md, Typed Libraries: a build package that builds a typed library and a program calling it, which
 * loads the library, checks its imports against the library's interface record and calls through it.
 */
TEST(Build, LinksTypedLibraries)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;
	hemera::reset_build_registry();

	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "typed_libraries";
	std::filesystem::create_directories(output_folder);
	const std::string library = (output_folder / "maths").string();
	const std::string program = (output_folder / "program").string();
	std::filesystem::remove(library + ".dll");
	std::filesystem::remove(program + ".exe");
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("typed_libraries") / "build");
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.output_name = (output_folder / "build").string();
	options.settings = { { "library", library }, { "program", program } };

	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0) << "first error: " << static_cast<int>(hemera::error_list()->front());
	ASSERT_EQ(hemera::build_registry().targets.size(), 2u);
	hemera::Allocator<> alloc;
	EXPECT_TRUE(hemera::build_targets(program_info.get(), options, alloc));
	EXPECT_EQ(hemera::error_count(), 0);
	EXPECT_EQ(std::system(std::format("\"{}.exe\"", program).c_str()), 42);

	// Kept, to check the others against
	const std::string first = (output_folder / "first_maths.dll").string();
	std::filesystem::copy_file(library + ".dll", first, std::filesystem::copy_options::overwrite_existing);
	std::ostringstream same;
	EXPECT_EQ(hemera::check_interface(first, library + ".dll", same), 0) << same.str();

	// Built again with one more export: it can stand in, and the program runs with it
	hemera::reset_build_registry();
	ASSERT_TRUE(build_typed_library(scenario("typed_libraries") / "grown_maths", library));
	std::ostringstream grown;
	EXPECT_EQ(hemera::check_interface(first, library + ".dll", grown), 0) << grown.str();
	EXPECT_EQ(std::system(std::format("\"{}.exe\"", program).c_str()), 42);

	// Built again with add's type changed, where the program loads it: refused, naming add, and by the check too
	hemera::reset_build_registry();
	ASSERT_TRUE(build_typed_library(scenario("typed_libraries") / "changed_maths", library));
	std::ostringstream changed;
	EXPECT_EQ(hemera::check_interface(first, library + ".dll", changed), 1);
	EXPECT_NE(changed.str().find("add: its type changed"), std::string::npos) << changed.str();
	const std::filesystem::path error_file = output_folder / "error.txt";
	EXPECT_EQ(std::system(std::format("\"\"{}.exe\" 2> \"{}\"\"", program, error_file.string()).c_str()), 1);
	const std::string error = read_file(error_file);
	EXPECT_NE(error.find("can't bind add from the library maths.dll: it exports it with another type"), std::string::npos) << error;
	module.erase();
}

/*
 * The parallel build scenario's build package, checked, then its targets built with jobs at once, the outputs in
 * build_parallel's output folder: whether the build worked.
 */
static bool build_at_once(uint32_t jobs, bool broken) {
	hemera::reset_reporting_storage();
	hemera::reset_build_registry();

	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_parallel";
	std::filesystem::create_directories(output_folder);
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("build_parallel") / "build");
	options.output_name = (output_folder / "build").string();
	options.jobs = jobs;
	for (int i = 0; i < 4; ++i) {
		const std::string output = (output_folder / std::format("app_{}", i)).string();
		std::filesystem::remove(output + ".exe");
		options.settings.emplace_back(std::format("output_{}", i), output);
	}
	options.settings.emplace_back("broken", broken ? "yes" : "no");
	options.settings.emplace_back("broken_output", (output_folder / "broken").string());

	hemera::kick_off_processing(program_info.get(), &options);
	if (hemera::error_count() != 0) {
		module.erase();
		return false;
	}
	hemera::Allocator<> alloc;
	const bool built = hemera::build_targets(program_info.get(), options, alloc);
	hemera::reset_build_registry();
	module.erase();
	return built;
}

static std::string parallel_output(int i) {
	return (std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_parallel" / std::format("app_{}.exe", i)).string();
}

// docs/compilation.md, Build Packages: targets built at once, each with its own settings.
TEST(Build, BuildsTargetsAtOnce)
{
	StringCacheGuard string_cache;
	ASSERT_TRUE(build_at_once(4, false));
	EXPECT_EQ(hemera::error_count(), 0);
	for (int i = 0; i < 4; ++i) {
		EXPECT_EQ(std::system(std::format("\"{}\"", parallel_output(i)).c_str()), 10 + i) << parallel_output(i);
	}
}

// Built at once, the outputs are what they are built one at a time (docs/compilation.md, Deterministic Output).
TEST(Build, BuildsTheSameAtOnce)
{
	StringCacheGuard string_cache;
	ASSERT_TRUE(build_at_once(1, false));
	std::vector<std::string> one_at_a_time;
	for (int i = 0; i < 4; ++i) {
		std::ifstream file(parallel_output(i), std::ios::binary);
		one_at_a_time.emplace_back(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>());
	}
	ASSERT_TRUE(build_at_once(4, false));
	for (int i = 0; i < 4; ++i) {
		std::ifstream file(parallel_output(i), std::ios::binary);
		const std::string at_once((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
		EXPECT_FALSE(at_once.empty());
		EXPECT_TRUE(at_once == one_at_a_time[static_cast<size_t>(i)]) << parallel_output(i) << " differs";
	}
}

/*
 * A #foreign function that can't be generated, taking a struct with something in it C doesn't have, generated apart from
 * any body (--generate-all): its error names the file it's declared in, and why.
 */
TEST(Hosted, ReportsForeignFunctionsInTheirOwnFile)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;

	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "foreign_by_value");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("foreign_by_value"));
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.output_name = (std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "foreign_by_value").string();
	options.generate_all = true;

	hemera::ReportScope scope;
	hemera::set_report_scope(&scope);
	hemera::kick_off_processing(program_info.get(), &options);
	EXPECT_EQ(hemera::error_count(), 0);
	EXPECT_FALSE(hemera::generate_program(program_info.get(), options, module));
	hemera::set_report_scope(nullptr);
	const std::string reported = scope.output + scope.errors_output;
	EXPECT_NE(reported.find("foreign_by_value.hsc(15,30): error hemera:E5002"), std::string::npos) << reported;
	EXPECT_NE(reported.find("can only take and give C's values"), std::string::npos) << reported;

	module.erase();
}

/*
 * A folder of its own holding hemera_library_paths.lib, an import library for kernel32's GetCurrentProcessId, which
 * scenarios/library_paths calls: a library the linker finds only when it's told where.
 */
static std::filesystem::path library_paths_folder() {
	const std::filesystem::path folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "library_paths" / "libs";
	std::filesystem::create_directories(folder);
	llvm::object::COFFShortExport process_id;
	process_id.Name = "GetCurrentProcessId";
	llvm::Error error = llvm::object::writeImportLibrary("kernel32.dll", (folder / "hemera_library_paths.lib").string(), { process_id },
		llvm::COFF::IMAGE_FILE_MACHINE_AMD64, false);
	EXPECT_FALSE(static_cast<bool>(error)) << llvm::toString(std::move(error));
	return std::filesystem::canonical(folder);
}

// docs/compilation.md, Linking: --library-path's folders, where the linker finds a #library's import library.
TEST(Hosted, FindsLibrariesInLibraryPaths)
{
	run_hosted("library_paths", hemera::TargetStackCheck::Off, 42, "", false, false, false, { library_paths_folder() });
}

// A target's library_paths, which a build package gives, reaching its linker.
TEST(Build, PassesLibraryPathsToTargets)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;
	hemera::reset_build_registry();

	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	const std::filesystem::path libraries = library_paths_folder();
	const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "library_paths" / "build";
	std::filesystem::create_directories(output_folder);
	const std::string output = (output_folder / "library_paths").string();
	std::filesystem::remove(output + ".exe");
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("library_paths_build") / "build");
	options.output_name = (output_folder / "build").string();
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.settings = { { "output", output }, { "libs", libraries.string() } };

	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0) << "first error: " << static_cast<int>(hemera::error_list()->front());
	ASSERT_EQ(hemera::build_registry().targets.size(), 1u);
	hemera::Allocator<> alloc;
	EXPECT_TRUE(hemera::build_targets(program_info.get(), options, alloc));
	EXPECT_EQ(hemera::error_count(), 0);
	EXPECT_EQ(std::system(std::format("\"{}.exe\"", output).c_str()), 42);

	hemera::reset_build_registry();
	module.erase();
}

/*
 * hemera_library_paths.lib in folder, an import library for kernel32's GetCurrentProcessId, and for
 * GetCurrentThreadId too if both: two libraries whose bytes differ, though either links scenarios/library_paths.
 */
static void write_library_paths_library(const std::filesystem::path& folder, bool both) {
	std::filesystem::create_directories(folder);
	std::vector<llvm::object::COFFShortExport> exports(1);
	exports[0].Name = "GetCurrentProcessId";
	if (both) {
		exports.emplace_back();
		exports[1].Name = "GetCurrentThreadId";
	}
	llvm::Error error = llvm::object::writeImportLibrary("kernel32.dll", (folder / "hemera_library_paths.lib").string(), exports,
		llvm::COFF::IMAGE_FILE_MACHINE_AMD64, false);
	EXPECT_FALSE(static_cast<bool>(error)) << llvm::toString(std::move(error));
}

/*
 * scenarios/library_paths_build, its library folder libraries, built to output with the build cache in cache: whether
 * it built.
 */
static bool build_library_paths_cached(const std::filesystem::path& libraries, const std::string& output,
	const std::filesystem::path& cache) {
	hemera::reset_reporting_storage();
	hemera::reset_build_registry();
	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("library_paths_build") / "build");
	options.output_name = output + "_build";
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.settings = { { "output", output }, { "libs", libraries.string() } };
	options.use_cache = true;
	options.cache_folder = cache;
	hemera::kick_off_processing(program_info.get(), &options);
	hemera::Allocator<> alloc;
	const bool built = hemera::error_count() == 0 && hemera::build_targets(program_info.get(), options, alloc)
		&& hemera::error_count() == 0;
	hemera::reset_build_registry();
	module.erase();
	return built;
}

// The entries the build cache in cache holds for programs, each holding its outputs, not a target's record.
static size_t program_entries(const std::filesystem::path& cache) {
	size_t count = 0;
	for (const std::filesystem::path& entry : cache_entries(cache)) {
		count += std::filesystem::is_regular_file(entry / "0") ? 1 : 0;
	}
	return count;
}

/*
 * docs/compilation.md, The Build Cache: a library a program links, changed in its library folder, is in the program's
 * key, so the program is linked again rather than taken from the cache; unchanged, it's taken.
 */
TEST(Build, LinksAgainWhenALinkedLibraryChanges)
{
	StringCacheGuard string_cache;
	const std::filesystem::path folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_cache_library";
	const std::filesystem::path cache = folder / "cache";
	const std::filesystem::path libraries = folder / "libs";
	std::filesystem::remove_all(folder);
	write_library_paths_library(libraries, false);
	const std::string output = (folder / "library_paths").string();
	ASSERT_TRUE(build_library_paths_cached(std::filesystem::canonical(libraries), output, cache));
	EXPECT_EQ(std::system(std::format("\"{}.exe\"", output).c_str()), 42);
	ASSERT_EQ(program_entries(cache), 1u);
	ASSERT_TRUE(build_library_paths_cached(std::filesystem::canonical(libraries), output, cache));
	EXPECT_EQ(program_entries(cache), 1u);
	// Its bytes changed, in the same folder under the same name
	write_library_paths_library(libraries, true);
	ASSERT_TRUE(build_library_paths_cached(std::filesystem::canonical(libraries), output, cache));
	EXPECT_EQ(std::system(std::format("\"{}.exe\"", output).c_str()), 42);
	EXPECT_EQ(program_entries(cache), 2u);
}

// A target that doesn't check fails the build, reporting its own error once, and the others still build.
TEST(Build, ReportsEachTargetsErrors)
{
	StringCacheGuard string_cache;
	hemera::disable_reporting_printing();
	EXPECT_FALSE(build_at_once(4, true));
	hemera::enable_reporting_printing();
	ASSERT_NE(hemera::error_list(), nullptr);
	EXPECT_EQ(hemera::error_list()->size(), 1u);
	EXPECT_EQ(std::count(hemera::error_list()->begin(), hemera::error_list()->end(), hemera::ErrorCode::E4008), 1);
	for (int i = 0; i < 4; ++i) {
		EXPECT_EQ(std::system(std::format("\"{}\"", parallel_output(i)).c_str()), 10 + i) << parallel_output(i);
	}
}

// A build package that finds what to build: it lists a folder's subfolders, loads each one, and builds the
// packages that say they're programs.
TEST(Build, BuildsDiscoveredTargets)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;
	hemera::reset_build_registry();

	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "build_discovery";
	std::filesystem::create_directories(output_folder);
	const std::string output = (output_folder / "alpha").string();
	std::filesystem::remove(output + ".exe");
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("build_discovery") / "build");
	options.output_name = (output_folder / "build").string();
	options.builtin_paths[hemera::BuiltinPackage::STD] = std::filesystem::canonical(std_folder());
	options.settings = { { "output", output } };

	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0) << "first error: " << static_cast<int>(hemera::error_list()->front());
	ASSERT_EQ(hemera::build_registry().targets.size(), 1u);
	EXPECT_EQ(hemera::build_registry().targets[0].name, "alpha");
	hemera::Allocator<> alloc;
	EXPECT_TRUE(hemera::build_targets(program_info.get(), options, alloc));
	EXPECT_EQ(hemera::error_count(), 0);
	EXPECT_EQ(std::system(std::format("\"{}.exe\"", output).c_str()), 11);

	hemera::reset_build_registry();
	module.erase();
}

/*
 * What add_target reads that only shows in what's built: a configuration that doesn't follow the debug info, which the
 * target's code reads; a linker by its path, here lld-link copied under a name of its own, and one by a name not on the
 * PATH, whose target fails to link; and a max_frame_size that a function's frame is larger than, which is its target's
 * error. The other targets still build.
 */
TEST(Build, ReadsTargetOptions)
{
	hemera::reset_reporting_storage();
	StringCacheGuard string_cache;
	hemera::reset_build_registry();

	mlir::MLIRContext context;
	context.loadDialect<mlir::BuiltinDialect>();
	context.loadDialect<hmir::HemeraDialect>();
	mlir::OpBuilder builder(&context);
	mlir::ModuleOp module = mlir::ModuleOp::create(builder, builder.getUnknownLoc(), "build");
	auto program_info = std::make_unique<hemera::ProgramInfo>(&context, &builder, &module);

	const std::filesystem::path output_folder = std::filesystem::path(HEMERA_TEST_OUTPUT_DIR) / "target_options";
	std::filesystem::create_directories(output_folder / "linker");
	// lld picks its flavor from its name, which ends in link
	llvm::ErrorOr<std::string> lld_link = llvm::sys::findProgramByName("lld-link");
	ASSERT_TRUE(static_cast<bool>(lld_link));
	const std::filesystem::path linker = output_folder / "linker" / "custom-link.exe";
	std::filesystem::copy_file(*lld_link, linker, std::filesystem::copy_options::overwrite_existing);
	const std::string configured = (output_folder / "configured").string();
	const std::string unlinked = (output_folder / "unlinked").string();
	const std::string framed = (output_folder / "framed").string();
	for (const std::string& output : { configured, unlinked, framed }) {
		std::filesystem::remove(output + ".exe");
	}
	hemera::Options options;
	options.input = std::filesystem::canonical(scenario("target_options") / "build");
	options.output_name = (output_folder / "build").string();
	options.settings = { { "configured_output", configured }, { "unlinked_output", unlinked }, { "framed_output", framed },
		{ "linker", linker.string() } };

	hemera::kick_off_processing(program_info.get(), &options);
	ASSERT_EQ(hemera::error_count(), 0) << "first error: " << static_cast<int>(hemera::error_list()->front());
	ASSERT_EQ(hemera::build_registry().targets.size(), 3u);
	hemera::disable_reporting_printing();
	hemera::Allocator<> alloc;
	EXPECT_FALSE(hemera::build_targets(program_info.get(), options, alloc));
	hemera::enable_reporting_printing();
	ASSERT_NE(hemera::error_list(), nullptr);
	std::string reported;
	for (const std::string& message : *hemera::error_messages()) {
		reported += message + '\n';
	}
	EXPECT_EQ(hemera::error_list()->size(), 2u) << reported;
	EXPECT_EQ(std::count(hemera::error_list()->begin(), hemera::error_list()->end(), hemera::ErrorCode::E7000), 1) << reported;
	EXPECT_EQ(std::count(hemera::error_list()->begin(), hemera::error_list()->end(), hemera::ErrorCode::E6001), 1) << reported;
	EXPECT_NE(reported.find("hemera-no-such-linker isn't beside the compiler or on the PATH"), std::string::npos) << reported;
	EXPECT_NE(reported.find("framed.fill's stack frame is"), std::string::npos) << reported;
	EXPECT_NE(reported.find("more than the target's max_frame_size of 16384"), std::string::npos) << reported;
	EXPECT_FALSE(std::filesystem::exists(unlinked + ".exe"));
	EXPECT_FALSE(std::filesystem::exists(framed + ".exe"));
	EXPECT_EQ(std::system(std::format("\"{}.exe\"", configured).c_str()), 42);

	hemera::reset_build_registry();
	module.erase();
}
