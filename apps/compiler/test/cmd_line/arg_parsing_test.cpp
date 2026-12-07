#include <format>
#include <filesystem>

#include "gtest/gtest.h"

#include "cmd_line/arg_parsing.h"
#include "cmd_line/cmd_line_utils.h"
#include "cmd_line/options.h"
#include "util/console.h"

using hemera::arg_parse::Option;
using hemera::arg_parse::UnprocessedOptions;
using hemera::Allocator;

/*
 * The command line and paths are UTF-8 on Windows through utf8.manifest, which the tests have as the compiler does;
 * without it, a path or argument outside the system's code page is turned into question marks
 */
TEST(ArgParsingTest, ProcessCodePageIsUtf8)
{
	EXPECT_TRUE(hemera::process_code_page_is_utf8());
}

TEST(ArgParsingTest, OptionsWithoutArgs)
{
	Allocator<> alloc;
	
	char application[] = "hemera.exe";
	char debug_info[] = "-d";
	char help[] = "--help";
	char stop_before_assembly[] = "-S";
	char stop_before_link[] = "-c";
	char version[] = "--version";
	char check[] = "--check";

	std::vector<std::pair<char*, Option>> options;
	options.push_back(std::make_pair(debug_info, Option::DEBUG_INFO));
	options.push_back(std::make_pair(help, Option::HELP));
	options.push_back(std::make_pair(stop_before_assembly, Option::STOP_BEFORE_ASSEMBLY));
	options.push_back(std::make_pair(stop_before_link, Option::STOP_BEFORE_LINK));
	options.push_back(std::make_pair(version, Option::VERSION));
	options.push_back(std::make_pair(check, Option::CHECK));

	char* arguments[] = { application, nullptr };
	UnprocessedOptions output{ alloc };

	for (const auto& input : options) {
		arguments[1] = input.first;
		output.options.clear();

		bool result = hemera::arg_parse::parse_arguments(2, arguments, output, alloc);

		EXPECT_TRUE(result);
		EXPECT_EQ(output.options.size(), 1);
		EXPECT_EQ(output.options[0], input.second);
		EXPECT_EQ(output.options_with_values.size(), 0);
		EXPECT_EQ(output.input.size(), 0);
	}
	
}

TEST(ArgParsingTest, OutputArg)
{
	Allocator<> alloc;

	char application[] = "hemera.exe";
	const char* value = "example.exe";
	std::string output_string = std::format("-o={}", value);
	char* output_chars = output_string.data();

	char* arguments[] = { application, output_chars };
	UnprocessedOptions output{ alloc };

	bool result = hemera::arg_parse::parse_arguments(2, arguments, output, alloc);

	EXPECT_TRUE(result);
	EXPECT_EQ(output.options.size(), 0);
	EXPECT_EQ(output.options_with_values.size(), 1);
	EXPECT_EQ(output.options_with_values[0].option, Option::OUTPUT);
	EXPECT_EQ(strncmp(output.options_with_values[0].values[0].c_str(), value, strlen(value)), 0);
	EXPECT_EQ(output.input.size(), 0);
}

// -o value, as well as -o=value: the next argument is the value, and what follows is the input
TEST(ArgParsingTest, OutputArgSeparate)
{
	Allocator<> alloc;

	char application[] = "hemera.exe";
	char flag[] = "-o";
	char value[] = "example.exe";
	char input[] = "program";

	char* arguments[] = { application, flag, value, input };
	UnprocessedOptions output{ alloc };

	bool result = hemera::arg_parse::parse_arguments(4, arguments, output, alloc);

	EXPECT_TRUE(result);
	EXPECT_EQ(output.options.size(), 0);
	ASSERT_EQ(output.options_with_values.size(), 1);
	EXPECT_EQ(output.options_with_values[0].option, Option::OUTPUT);
	EXPECT_EQ(strcmp(output.options_with_values[0].values[0].c_str(), "example.exe"), 0);
	EXPECT_EQ(strcmp(output.input.c_str(), "program"), 0);
}

TEST(ArgParsingTest, ErrorStartingWithEquals)
{
	Allocator<> alloc;

	char application[] = "hemera.exe";
	char invalid[] = "=123";

	char* arguments[] = { application, invalid };
	UnprocessedOptions output{ alloc };

	bool result = hemera::arg_parse::parse_arguments(2, arguments, output, alloc);

	EXPECT_FALSE(result);
}

TEST(ArgParsingTest, ErrorMissingArg)
{
	Allocator<> alloc;

	char application[] = "hemera.exe";
	char invalid[] = "-o";

	char* arguments[] = { application, invalid };
	UnprocessedOptions output{ alloc };

	bool result = hemera::arg_parse::parse_arguments(2, arguments, output, alloc);

	EXPECT_FALSE(result);
}

TEST(ArgParsingTest, ErrorExtraArg)
{
	Allocator<> alloc;

	char application[] = "hemera.exe";
	char invalid[] = "-c=a,b,c";

	char* arguments[] = { application, invalid };
	UnprocessedOptions output{ alloc };

	bool result = hemera::arg_parse::parse_arguments(2, arguments, output, alloc);

	EXPECT_FALSE(result);
}

// Flags can follow the package path, as they can come before it, in either form
TEST(ArgParsingTest, FlagsAfterInput)
{
	Allocator<> alloc;

	char application[] = "hemera.exe";
	char before[] = "-d";
	char input[] = "program";
	char equals[] = "-o=test.exe";
	char flag[] = "--check";
	char separate[] = "--setting";
	char value[] = "targets=kernel";

	char* arguments[] = { application, before, input, equals, flag, separate, value };
	UnprocessedOptions output{ alloc };

	bool result = hemera::arg_parse::parse_arguments(7, arguments, output, alloc);

	EXPECT_TRUE(result);
	EXPECT_EQ(strcmp(output.input.c_str(), "program"), 0);
	EXPECT_EQ(output.options.size(), 2);
	ASSERT_EQ(output.options_with_values.size(), 2);
	EXPECT_EQ(output.options_with_values[0].option, Option::OUTPUT);
	EXPECT_EQ(strcmp(output.options_with_values[0].values[0].c_str(), "test.exe"), 0);
	EXPECT_EQ(strcmp(output.options_with_values[1].values[0].c_str(), "targets=kernel"), 0);
}

// One package path: a second is refused, not taken in place of the first
TEST(ArgParsingTest, ErrorTwoInputs)
{
	Allocator<> alloc;

	char application[] = "hemera.exe";
	char first[] = "program";
	char flag[] = "-d";
	char second[] = "other";

	char* arguments[] = { application, first, flag, second };
	UnprocessedOptions output{ alloc };

	bool result = hemera::arg_parse::parse_arguments(4, arguments, output, alloc);

	EXPECT_FALSE(result);
	EXPECT_EQ(strcmp(output.input.c_str(), "program"), 0);
}

TEST(ArgParsingTest, ErrorUnknownFlag)
{
	Allocator<> alloc;

	char application[] = "hemera.exe";
	char invalid[] = "-this-does-not-exist";

	char* arguments[] = { application, invalid };
	UnprocessedOptions output{ alloc };

	bool result = hemera::arg_parse::parse_arguments(2, arguments, output, alloc);

	EXPECT_FALSE(result);
}

// --output=program.exe names program.exe, not program.exe.exe: the extension linking adds is taken off first
TEST(ArgParsingTest, OutputStemDropsTheLinkedExtension)
{
	using hemera::OSType;
	EXPECT_EQ(hemera::output_stem("program.exe", OSType::Win32, false), "program");
	EXPECT_EQ(hemera::output_stem("Program.EXE", OSType::Win32, false), "Program");
	EXPECT_EQ(hemera::output_stem("maths.dll", OSType::Win32, true), "maths");
	EXPECT_EQ(hemera::output_stem("program", OSType::Win32, false), "program");
	EXPECT_EQ(hemera::output_stem("program.v2", OSType::Win32, false), "program.v2");
	EXPECT_EQ(hemera::output_stem("maths.dll", OSType::Win32, false), "maths.dll");
	EXPECT_EQ(hemera::output_stem(".exe", OSType::Win32, false), ".exe");
	EXPECT_EQ(hemera::output_stem("program.exe", OSType::Linux, false), "program.exe");
}

// Every name --list prints is one its flag accepts, so the list and the parser can't drift apart
TEST(ArgParsingTest, ListedNamesAreAccepted)
{
	Allocator<> alloc;

	char application[] = "hemera.exe";
	std::string folder = std::filesystem::temp_directory_path().string();

	for (std::string_view category : hemera::list_categories()) {
		std::span<const char* const> names = hemera::listed_names(category);
		EXPECT_FALSE(names.empty()) << category;
		for (const char* name : names) {
			std::string flag = std::format("--{}={}", category, name);
			char* arguments[] = { application, flag.data(), folder.data() };
			UnprocessedOptions parsed{ alloc };
			ASSERT_TRUE(hemera::arg_parse::parse_arguments(3, arguments, parsed, alloc)) << flag;

			hemera::Options options;
			EXPECT_TRUE(hemera::process_command_line_args(parsed, options)) << flag;
		}
	}
	EXPECT_TRUE(hemera::listed_names("cpu").empty());
	// A flag's short name lists what its long name does
	for (auto [short_name, long_name] : { std::pair{ "arch", "architecture" }, std::pair{ "subarch", "subarchitecture" },
			std::pair{ "env", "environment" }, std::pair{ "obj", "object-format" } }) {
		EXPECT_EQ(hemera::listed_names(short_name).data(), hemera::listed_names(long_name).data()) << short_name;
	}
}

// A name no flag knows, or a second stage flag, stops the build rather than leaving the default in place
TEST(ArgParsingTest, UnknownNamesAndSecondStagesAreRejected)
{
	Allocator<> alloc;

	char application[] = "hemera.exe";
	std::string folder = std::filesystem::temp_directory_path().string();

	std::vector<std::vector<std::string>> rejected;
	for (std::string_view category : hemera::list_categories()) {
		rejected.push_back({ std::format("--{}=bogus", category) });
	}
	rejected.push_back({ "--check", "-c" });
	rejected.push_back({ "-S", "-S" });

	for (std::vector<std::string>& flags : rejected) {
		std::vector<char*> arguments = { application };
		for (std::string& flag : flags) {
			arguments.push_back(flag.data());
		}
		arguments.push_back(folder.data());
		UnprocessedOptions parsed{ alloc };
		ASSERT_TRUE(hemera::arg_parse::parse_arguments(static_cast<int>(arguments.size()), arguments.data(), parsed, alloc))
			<< flags[0];

		hemera::Options options;
		EXPECT_FALSE(hemera::process_command_line_args(parsed, options)) << flags[0];
	}
}
