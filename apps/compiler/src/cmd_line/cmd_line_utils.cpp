#include "cmd_line/cmd_line_utils.h"

#include <algorithm>
#include <cctype>
#include <charconv>
#include <filesystem>
#include <iostream>
#include <ranges>
#include <string_view>
#include <span>
#include <vector>

#include "version.h"
#include "cmd_line/arg_parsing.h"
#include "error/reporting.h"
#include "util/logger.h"

#include "llvm/Support/FileSystem.h"
#include "llvm/Support/Program.h"

namespace hemera {

	static bool package_name_matches(std::string_view value1, std::string_view value2) {
		if (value1.size() != value2.size()) {
			return false;
		}
		return std::equal(value1.begin(), value1.end(), value2.begin(), value2.end(),
			[](char a, char b) {
				return std::tolower(static_cast<unsigned char>(a)) ==
					std::tolower(static_cast<unsigned char>(b));
			});
	}

	hemera::Options* handle_command_line(int argc, char* argv[], Allocator<> main_alloc, bool* all_fine) {
		Allocator<> arg_alloc;

		arg_parse::UnprocessedOptions* command_line_options =
			arg_alloc.new_object<arg_parse::UnprocessedOptions>(arg_alloc);

		if (!arg_parse::parse_arguments(argc, argv, *command_line_options,
			arg_alloc)) {
			std::cout << "Error parsing arguments!" << std::endl;

			print_command_line_help();
			*all_fine = false;
			return nullptr;
		}

		for (const auto& option : command_line_options->options) {
			if (option == arg_parse::Option::HELP) {
				print_command_line_help();
				return nullptr;
			}

			if (option == arg_parse::Option::VERSION) {
				print_command_line_version();
				return nullptr;
			}
		}

		for (const auto& option_with_value : command_line_options->options_with_values) {
			if (option_with_value.option == arg_parse::Option::LIST) {
				for (const auto& value : option_with_value.values) {
					print_command_line_arg_list(value);
				}
				return nullptr;
			}
		}

		if (command_line_options->input.empty()) {
			std::cout << "Missing input folder! Please provide a path to a package." 
				<< std::endl;
			*all_fine = false;
			return nullptr;
		}

		hemera::Options* options = main_alloc.new_object<hemera::Options>();
		if (!process_command_line_args(*command_line_options, *options)) {
			std::cout << "Error parsing arguments!" << std::endl;

			print_command_line_help();
			*all_fine = false;
			return nullptr;
		}

		return options;
	}

	void print_command_line_help() {
		using std::cout;
		using std::endl;

		cout << "Usage: hemera [<optional flags>...] <package path> [<optional flags>...]" << endl;
		cout << "       hemera --list=<type(s)>" << endl;
		cout << "       hemera --symbolize=<program> <offset>...   Files and lines of a stack trace's offsets" << endl;
		cout << "       hemera --check-interface=<old> <new>       Whether a typed library can stand in for an older one" << endl;
		cout << "       hemera --serve                             Stay running, checking what's asked over standard input" << endl;
		cout << "Flags:" << endl;

		static const char* ARG_STRING = "=value";
		static const size_t ARG_STRING_LEN = strlen(ARG_STRING);
		static const char* MULTIPLE_ARGS_STRING = "=arg1,arg2,...";
		static const size_t MULTIPLE_ARGS_STRING_LEN
			= strlen(MULTIPLE_ARGS_STRING);

		size_t longest_flag = 0;
		for (const auto& arg : arg_parse::NAMED_OPTIONS) {
			size_t total_length = 0;
			for (const auto& name_mapping : arg_parse::OPTION_MAPPINGS) {
				if (arg.option == name_mapping.option) {
					if (total_length > 0) {
						// Comma and space between items
						total_length += 2;
					}
					total_length += name_mapping.name_length;
				}
			}

			if (arg.has_args) {
				if (arg.multiple_args) {
					total_length += MULTIPLE_ARGS_STRING_LEN;
				}
				else {
					total_length += ARG_STRING_LEN;
				}
			}
			longest_flag = std::max(total_length, longest_flag);
		}

		const size_t total_space = longest_flag + 1;
		LOG_ASSERT(total_space < 80);

		for (const auto& arg : arg_parse::NAMED_OPTIONS) {
			size_t length_used = 0;

			for (const auto& name_mapping : arg_parse::OPTION_MAPPINGS) {
				if (arg.option != name_mapping.option) {
					continue;
				}
				if (length_used > 0) {
					// We already listed an option
					cout << ", ";
					length_used += 2;
				}
				cout << name_mapping.name;
				length_used += name_mapping.name_length;
			}

			if (arg.has_args) {
				if (arg.multiple_args) {
					cout << MULTIPLE_ARGS_STRING;
					length_used += MULTIPLE_ARGS_STRING_LEN;
				}
				else {
					cout << ARG_STRING;
					length_used += ARG_STRING_LEN;
				}
			}

			cout << std::string(total_space - length_used, ' ');

			// Word wrapping hell
			std::streamsize remaining_summary =
				static_cast<std::streamsize>(strlen(arg.summary));
			const std::streamsize description_space =
				80 - static_cast<std::streamsize>(total_space);
			const std::string full_padding = std::string(total_space, ' ');
			std::streamsize end_of_word = 0;
			const char* current_line_start = arg.summary;
			bool has_wrapped = false;

			while (remaining_summary > 0) {
				if (has_wrapped) {
					cout << full_padding;
				}
				if (description_space >= remaining_summary) {
					// the rest fits on this line
					cout.write(current_line_start, remaining_summary);
					break;
				}
				else {
					// we need to break

					// Find the first space working back from where we need to wrap
					end_of_word = std::min(description_space, remaining_summary);
					while (*(current_line_start + end_of_word) != ' ' && end_of_word > 0) {
						end_of_word -= 1;
					}
					LOG_ASSERT(end_of_word > 0
						&& "Stop using diabolically long words in the description please");

					cout.write(current_line_start, end_of_word);
					cout << endl;

					has_wrapped = true;
					if (*(current_line_start + end_of_word) == ' ') {
						// We wrapped on a space, so skip that space
						current_line_start += 1;
						remaining_summary -= 1;
					}
					current_line_start += end_of_word;
					remaining_summary -= end_of_word;
				}
			}

			cout << endl;
		}
	}

	void print_command_line_version() {
		std::cout << "Hemera compiler version " << VERSION_STR << std::endl;
		std::cout << VERSION_COPYRIGHT_STR << std::endl;
	}

	namespace {
		// The names each flag --list knows takes, in lowercase, as process_command_line_args parses them
		constexpr const char* ARCHITECTURES[] = { "aarch64", "aarch64_32", "arm", "riscv64", "x86", "x86_64" };
		constexpr const char* SUBARCHITECTURES[] = {
			"none", "armsubarch_v9_7a", "armsubarch_v9_6a", "armsubarch_v9_5a", "armsubarch_v9_4a", "armsubarch_v9_3a",
			"armsubarch_v9_2a", "armsubarch_v9_1a", "armsubarch_v9", "armsubarch_v8_9a", "armsubarch_v8_8a",
			"armsubarch_v8_7a", "armsubarch_v8_6a", "armsubarch_v8_5a", "armsubarch_v8_4a", "armsubarch_v8_3a",
			"armsubarch_v8_2a", "armsubarch_v8_1a", "armsubarch_v8", "armsubarch_v8r", "armsubarch_v8m_baseline",
			"armsubarch_v8m_mainline", "armsubarch_v8_1m_mainline", "armsubarch_v7", "armsubarch_v7em",
			"armsubarch_v7m", "armsubarch_v7s", "armsubarch_v7k", "armsubarch_v7ve", "armsubarch_v6", "armsubarch_v6m",
			"armsubarch_v6k", "armsubarch_v6t2", "armsubarch_v5", "armsubarch_v5te", "armsubarch_v4t",
			"aarch64subarch_arm64e", "aarch64subarch_arm64ec", "aarch64subarch_lfi" };
		constexpr const char* VENDORS[] = { "unknown", "amd", "apple", "intel", "pc" };
		// unknown is none's other name
		constexpr const char* OPERATING_SYSTEMS[] = {
			"none", "darwin", "freebsd", "linux", "macosx", "netbsd", "openbsd", "slopos", "uefi", "win32" };
		constexpr const char* ENVIRONMENTS[] = {
			"unknown", "eabi", "eabihf", "gnu", "gnueabi", "gnueabihf", "gnueabihft64", "gnueabit64", "gnuf32", "gnuf64",
			"gnuilp32", "gnusf", "gnut64", "gnux32", "itanium", "msvc", "musl", "muslabi64", "musleabi", "musleabihf",
			"muslf32", "muslsf", "muslx32" };
		constexpr const char* OBJECT_FORMATS[] = { "unknown", "coff", "elf", "macho" };

		struct ListCategory {
			// What --list takes, which is also the flag's long name, as --architecture is
			const char* name;
			// The flag's short name, which --list also takes, as --arch is; null when it has none
			const char* short_name;
			const char* heading;
			std::span<const char* const> names;
		};
		constexpr ListCategory LIST_CATEGORIES[] = {
			{ "architecture", "arch", "Architectures", ARCHITECTURES },
			{ "subarchitecture", "subarch", "Sub-architectures", SUBARCHITECTURES },
			{ "vendor", nullptr, "Vendors", VENDORS },
			{ "os", nullptr, "Operating systems", OPERATING_SYSTEMS },
			{ "environment", "env", "Environments", ENVIRONMENTS },
			{ "object-format", "obj", "Object formats", OBJECT_FORMATS },
		};

		// The category --list takes name for, by its long or short name; null for none
		const ListCategory* list_category(std::string_view name) {
			for (const ListCategory& category : LIST_CATEGORIES) {
				if (name == category.name || (category.short_name != nullptr && name == category.short_name)) {
					return &category;
				}
			}
			return nullptr;
		}
	}

	std::vector<std::string_view> list_categories() {
		std::vector<std::string_view> names;
		for (const ListCategory& category : LIST_CATEGORIES) {
			names.push_back(category.name);
		}
		return names;
	}

	std::span<const char* const> listed_names(std::string_view category) {
		const ListCategory* listed = list_category(category);
		return listed == nullptr ? std::span<const char* const>{} : listed->names;
	}

	void print_command_line_arg_list(const MyString& value) {
		using std::cout;
		using std::endl;

		const ListCategory* category = list_category(std::string_view(value.c_str(), value.size()));
		if (category != nullptr) {
			cout << category->heading << ":";
			for (const char* name : category->names) {
				cout << " " << name;
			}
			cout << endl;
			return;
		}
		cout << "Nothing to list for " << value << ": --list takes";
		for (const ListCategory& listed : LIST_CATEGORIES) {
			cout << " " << listed.name;
		}
		cout << endl;
	}

	/*
	 * Where std is when --install-path doesn't say: the nearest folder holding std, starting from
	 * the compiler's own folder and going up. That finds an installed layout (std next to bin) and
	 * the source tree the compiler was built in. The current folder when there's neither.
	 */
	static std::filesystem::path default_install_path() {
		static int anchor = 0;
		const std::string executable = llvm::sys::fs::getMainExecutable(nullptr, &anchor);
		if (executable.empty()) {
			return {};
		}
		std::error_code error;
		for (std::filesystem::path folder = std::filesystem::path(executable).parent_path();
			!folder.empty(); folder = folder.parent_path()) {
			if (std::filesystem::is_directory(folder / "std", error)) {
				return folder;
			}
			if (folder == folder.parent_path()) {
				break;
			}
		}
		return {};
	}

	bool process_command_line_args(const arg_parse::UnprocessedOptions& input,
		hemera::Options& output) {

		using std::cout;
		using std::endl;

		// Checked before canonical, which can't make a path that doesn't exist canonical
		const std::filesystem::path given(input.input);
		if (!std::filesystem::is_directory(given)) {
			cout << "Input folder ";
			cout << given;
			cout << " does not exist!";
			cout << endl;
			return false;
		}
		output.input = std::filesystem::canonical(given);

		bool architecture_seen = false;
		bool cpu_seen = false;
		bool cpu_features_seen = false;
		bool debug_info_seen = false;
		bool environment_seen = false;
		bool install_path_seen = false;
		bool no_cache = false;
		bool object_format_seen = false;
		bool os_seen = false;
		bool stage_seen = false;
		bool subarchitecture_seen = false;
		bool vendor_seen = false;
		bool optimization_seen = false;
		bool code_model_seen = false;
		bool relocation_model_seen = false;
		bool entry_seen = false;
		bool linker_script_seen = false;
		bool stack_check_seen = false;

		for (const auto& option : input.options) {
			switch (option) {
			case hemera::arg_parse::STOP_BEFORE_LOWERING:
				if (stage_seen) {
					std::cout << "Duplicate stage flag" << std::endl;
					return false;
				}
				output.build_extent = BuildExtent::COMPILE;
				stage_seen = true;
				break;
			case hemera::arg_parse::STOP_BEFORE_ASSEMBLY:
				if (stage_seen) {
					std::cout << "Duplicate stage flag" << std::endl;
					return false;
				}
				output.build_extent = BuildExtent::LOWER;
				stage_seen = true;
				break;
			case hemera::arg_parse::STOP_BEFORE_LINK:
				if (stage_seen) {
					std::cout << "Duplicate stage flag" << std::endl;
					return false;
				}
				output.build_extent = BuildExtent::ASSEMBLE;
				stage_seen = true;
				break;
			case hemera::arg_parse::CHECK:
				if (stage_seen) {
					std::cout << "Duplicate stage flag" << std::endl;
					return false;
				}
				output.build_extent = BuildExtent::CHECK;
				stage_seen = true;
				break;
			case hemera::arg_parse::DEBUG_INFO:
				if (debug_info_seen) {
					cout << "Duplicate debug flag" << endl;
					return false;
				}
				output.debug_info = true;
				debug_info_seen = true;
				break;
			case hemera::arg_parse::VALGRIND_SECRETS:
				output.valgrind_secrets = true;
				break;
			case hemera::arg_parse::TIME_PHASES:
				output.time_phases = true;
				break;
			case hemera::arg_parse::NO_CACHE:
				no_cache = true;
				break;
			case hemera::arg_parse::NO_DOCUMENTATION_CHECKS:
				output.check_documentation = false;
				break;
			case hemera::arg_parse::TEST:
				output.test = true;
				output.entry = std::string(TEST_ENTRY);
				break;
			case hemera::arg_parse::GENERATE_ALL:
				output.generate_all = true;
				break;
			case hemera::arg_parse::O0:
				if (optimization_seen) {
					cout << "Duplicate optimization level flag" << endl;
					return false;
				}
				output.optimization_level = OptimizationLevel::O0;
				optimization_seen = true;
				break;
			case hemera::arg_parse::O1:
				if (optimization_seen) {
					cout << "Duplicate optimization level flag" << endl;
					return false;
				}
				output.optimization_level = OptimizationLevel::O1;
				optimization_seen = true;
				break;
			case hemera::arg_parse::O2:
				if (optimization_seen) {
					cout << "Duplicate optimization level flag" << endl;
					return false;
				}
				output.optimization_level = OptimizationLevel::O2;
				optimization_seen = true;
				break;
			case hemera::arg_parse::O3:
				if (optimization_seen) {
					cout << "Duplicate optimization level flag" << endl;
					return false;
				}
				output.optimization_level = OptimizationLevel::O3;
				optimization_seen = true;
				break;
			case hemera::arg_parse::NO_RED_ZONE:
				output.red_zone = false;
				break;
			case hemera::arg_parse::ADDRESS_ZERO_IS_MEMORY:
				output.address_zero_is_memory = true;
				break;
			case hemera::arg_parse::CONTROL_FLOW_INTEGRITY:
				output.control_flow_integrity = true;
				break;
			case hemera::arg_parse::MODEL_CHECKED:
				output.model_checked = true;
				break;
			case hemera::arg_parse::ALLOW_RUN:
				output.allow_run = true;
				break;
			case hemera::arg_parse::NO_STARTUP_CODE:
				output.startup_code = false;
				break;
			case hemera::arg_parse::ARCHITECTURE:
			case hemera::arg_parse::CODE_MODEL:
			case hemera::arg_parse::CPU:
			case hemera::arg_parse::CPU_FEATURES:
			case hemera::arg_parse::ENTRY:
			case hemera::arg_parse::TEST_FILTER:
			case hemera::arg_parse::TEST_TAGS:
			case hemera::arg_parse::TEST_SEED:
			case hemera::arg_parse::TEST_RUNS:
			case hemera::arg_parse::FUZZ:
			case hemera::arg_parse::FUZZ_SECONDS:
			case hemera::arg_parse::FUZZ_RUNS:
			case hemera::arg_parse::FUZZ_FOLDER:
			case hemera::arg_parse::FUZZ_SEED:
			case hemera::arg_parse::ENVIRONMENT:
			case hemera::arg_parse::HELP:
			case hemera::arg_parse::INSTALL_PATH:
			case hemera::arg_parse::JOBS:
			case hemera::arg_parse::CACHE:
			case hemera::arg_parse::LINKER_SCRIPT:
			case hemera::arg_parse::SYSROOT:
			case hemera::arg_parse::LIBRARY_PATH:
			case hemera::arg_parse::LIST:
			case hemera::arg_parse::OBJECT_FORMAT:
			case hemera::arg_parse::OS:
			case hemera::arg_parse::OUTPUT:
			case hemera::arg_parse::PACKAGE_PATH:
			case hemera::arg_parse::SETTING:
			case hemera::arg_parse::OVERLAY:
			case hemera::arg_parse::DIAGNOSTICS:
			case hemera::arg_parse::INDEX:
			case hemera::arg_parse::TARGETS:
			case hemera::arg_parse::ALLOW_WARNINGS:
			case hemera::arg_parse::DENY_WARNINGS:
			case hemera::arg_parse::SHOW_INSERTED:
			case hemera::arg_parse::RELOCATION_MODEL:
			case hemera::arg_parse::STACK_CHECK:
			case hemera::arg_parse::SUBARCHITECTURE:
			case hemera::arg_parse::VENDOR:
			case hemera::arg_parse::VERSION:
				break;
			}
		}

		for (const auto& option_with_value : input.options_with_values) {

			MyString first_arg = option_with_value.values[0];
			
			std::transform(first_arg.begin(), first_arg.end(), 
				first_arg.begin(), [](unsigned char c) {
				return std::tolower(c);
			});

			switch (option_with_value.option) {
			case hemera::arg_parse::ARCHITECTURE:
				if (architecture_seen) {
					cout << "Duplicate architecture flag" << endl;
					return false;
				}

				if (strcmp("arm", first_arg.c_str()) == 0) {
					output.architecture = ArchType::arm;
					architecture_seen = true;
				}
				else if (strcmp("aarch64", first_arg.c_str()) == 0) {
					output.architecture = ArchType::aarch64;
					architecture_seen = true;
				}
				else if (strcmp("aarch64_32", first_arg.c_str()) == 0) {
					output.architecture = ArchType::aarch64_32;
					architecture_seen = true;
				}
				else if (strcmp("riscv64", first_arg.c_str()) == 0) {
					output.architecture = ArchType::riscv64;
					architecture_seen = true;
				}
				else if (strcmp("x86", first_arg.c_str()) == 0) {
					output.architecture = ArchType::x86;
					architecture_seen = true;
				}
				else if (strcmp("x86_64", first_arg.c_str()) == 0) {
					output.architecture = ArchType::x86_64;
					architecture_seen = true;
				}

				if (!architecture_seen) {
					cout << "Unrecognized architecture: " << first_arg << endl;
					return false;
				}
				break;
			case hemera::arg_parse::ENVIRONMENT:
				if (environment_seen) {
					cout << "Duplicate environment flag" << endl;
					return false;
				}
				
				if (strcmp("unknown", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::UnknownEnvironment;
					environment_seen = true;
				}
				else if (strcmp("gnu", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::GNU;
					environment_seen = true;
				}
				else if (strcmp("gnut64", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::GNUT64;
					environment_seen = true;
				}
				else if (strcmp("gnueabi", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::GNUEABI;
					environment_seen = true;
				}
				else if (strcmp("gnueabit64", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::GNUEABIT64;
					environment_seen = true;
				}
				else if (strcmp("gnueabihf", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::GNUEABIHF;
					environment_seen = true;
				}
				else if (strcmp("gnueabihft64", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::GNUEABIHFT64;
					environment_seen = true;
				}
				else if (strcmp("gnuf32", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::GNUF32;
					environment_seen = true;
				}
				else if (strcmp("gnuf64", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::GNUF64;
					environment_seen = true;
				}
				else if (strcmp("gnusf", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::GNUSF;
					environment_seen = true;
				}
				else if (strcmp("gnux32", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::GNUX32;
					environment_seen = true;
				}
				else if (strcmp("gnuilp32", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::GNUILP32;
					environment_seen = true;
				}
				else if (strcmp("eabi", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::EABI;
					environment_seen = true;
				}
				else if (strcmp("eabihf", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::EABIHF;
					environment_seen = true;
				}
				else if (strcmp("musl", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::Musl;
					environment_seen = true;
				}
				else if (strcmp("muslabi64", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::MuslABI64;
					environment_seen = true;
				}
				else if (strcmp("musleabi", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::MuslEABI;
					environment_seen = true;
				}
				else if (strcmp("musleabihf", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::MuslEABIHF;
					environment_seen = true;
				}
				else if (strcmp("muslf32", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::MuslF32;
					environment_seen = true;
				}
				else if (strcmp("muslsf", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::MuslSF;
					environment_seen = true;
				}
				else if (strcmp("muslx32", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::MuslX32;
					environment_seen = true;
				}
				else if (strcmp("msvc", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::MSVC;
					environment_seen = true;
				}
				else if (strcmp("itanium", first_arg.c_str()) == 0) {
					output.environment = EnvironmentType::Itanium;
					environment_seen = true;
				}

				if (!environment_seen) {
					cout << "Unrecognized environment: " << first_arg << endl;
					return false;
				}
				break;
			case hemera::arg_parse::OBJECT_FORMAT:
				if (object_format_seen) {
					cout << "Duplicate object-format flag" << endl;
					return false;
				}

				if (strcmp("unknown", first_arg.c_str()) == 0) {
					output.object_format = ObjectFormatType::UnknownObjectFormat;
					object_format_seen = true;
				}
				else if (strcmp("coff", first_arg.c_str()) == 0) {
					output.object_format = ObjectFormatType::COFF;
					object_format_seen = true;
				}
				else if (strcmp("elf", first_arg.c_str()) == 0) {
					output.object_format = ObjectFormatType::ELF;
					object_format_seen = true;
				}
				else if (strcmp("macho", first_arg.c_str()) == 0) {
					output.object_format = ObjectFormatType::MachO;
					object_format_seen = true;
				}

				if (!object_format_seen) {
					cout << "Unrecognized object format: " << first_arg << endl;
					return false;
				}
				break;
			case hemera::arg_parse::OS:
				if (os_seen) {
					cout << "Duplicate os flag" << endl;
					return false;
				}

				if (strcmp("unknown", first_arg.c_str()) == 0 || strcmp("none", first_arg.c_str()) == 0) {
					output.os = OSType::UnknownOS;
					os_seen = true;
				}
				else if (strcmp("darwin", first_arg.c_str()) == 0) {
					output.os = OSType::Darwin;
					os_seen = true;
				}
				else if (strcmp("freebsd", first_arg.c_str()) == 0) {
					output.os = OSType::FreeBSD;
					os_seen = true;
				}
				else if (strcmp("linux", first_arg.c_str()) == 0) {
					output.os = OSType::Linux;
					os_seen = true;
				}
				else if (strcmp("macosx", first_arg.c_str()) == 0) {
					output.os = OSType::MacOSX;
					os_seen = true;
				}
				else if (strcmp("netbsd", first_arg.c_str()) == 0) {
					output.os = OSType::NetBSD;
					os_seen = true;
				}
				else if (strcmp("openbsd", first_arg.c_str()) == 0) {
					output.os = OSType::OpenBSD;
					os_seen = true;
				}
				else if (strcmp("slopos", first_arg.c_str()) == 0) {
					output.os = OSType::SlopOS;
					os_seen = true;
				}
				else if (strcmp("uefi", first_arg.c_str()) == 0) {
					output.os = OSType::UEFI;
					os_seen = true;
				}
				else if (strcmp("win32", first_arg.c_str()) == 0) {
					output.os = OSType::Win32;
					os_seen = true;
				}

				if (!os_seen) {
					cout << "Unrecognized os: " << first_arg << endl;
					return false;
				}
				break;
			case hemera::arg_parse::SUBARCHITECTURE:
				if (subarchitecture_seen) {
					cout << "Duplicate subarchitecture flag" << endl;
					return false;
				}

				if (strcmp("none", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::NoSubArch;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v9_7a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v9_7a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v9_6a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v9_6a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v9_5a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v9_5a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v9_4a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v9_4a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v9_3a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v9_3a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v9_2a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v9_2a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v9_1a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v9_1a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v9", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v9;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8_9a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8_9a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8_8a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8_8a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8_7a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8_7a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8_6a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8_6a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8_5a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8_5a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8_4a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8_4a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8_3a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8_3a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8_2a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8_2a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8_1a", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8_1a;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8r", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8r;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8m_baseline", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8m_baseline;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8m_mainline", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8m_mainline;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v8_1m_mainline", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v8_1m_mainline;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v7", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v7;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v7em", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v7em;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v7m", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v7m;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v7s", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v7s;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v7k", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v7k;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v7ve", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v7ve;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v6", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v6;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v6m", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v6m;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v6k", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v6k;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v6t2", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v6t2;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v5", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v5;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v5te", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v5te;
					subarchitecture_seen = true;
				}
				else if (strcmp("armsubarch_v4t", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::ARMSubArch_v4t;
					subarchitecture_seen = true;
				}
				else if (strcmp("aarch64subarch_arm64e", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::AArch64SubArch_arm64e;
					subarchitecture_seen = true;
				}
				else if (strcmp("aarch64subarch_arm64ec", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::AArch64SubArch_arm64ec;
					subarchitecture_seen = true;
				}
				else if (strcmp("aarch64subarch_lfi", first_arg.c_str()) == 0) {
					output.subarchitecture = SubArchType::AArch64SubArch_lfi;
					subarchitecture_seen = true;
				}

				if (!subarchitecture_seen) {
					cout << "Unrecognized subarchitecture: " << first_arg << endl;
					return false;
				}
				break;
			case hemera::arg_parse::VENDOR:
				if (vendor_seen) {
					cout << "Duplicate vendor flag" << endl;
					return false;
				}

				if (strcmp("unknown", first_arg.c_str()) == 0) {
					output.vendor = VendorType::UnknownVendor;
					vendor_seen = true;
				}
				else if (strcmp("apple", first_arg.c_str()) == 0) {
					output.vendor = VendorType::Apple;
					vendor_seen = true;
				}
				else if (strcmp("pc", first_arg.c_str()) == 0) {
					output.vendor = VendorType::PC;
					vendor_seen = true;
				}
				else if (strcmp("amd", first_arg.c_str()) == 0) {
					output.vendor = VendorType::AMD;
					vendor_seen = true;
				}
				else if (strcmp("intel", first_arg.c_str()) == 0) {
					output.vendor = VendorType::Intel;
					vendor_seen = true;
				}

				if (!vendor_seen) {
					cout << "Unrecognized vendor: " << first_arg << endl;
					return false;
				}
				break;
			case hemera::arg_parse::CPU:
				//TODO(ches) can we validate this with llvm here?
				if (cpu_seen) {
					cout << "Duplicate cpu flag" << endl;
					return false;
				}
				cpu_seen = true;
				output.cpu = option_with_value.values[0];
				break;
			case hemera::arg_parse::CPU_FEATURES:
				//TODO(ches) can we validate this with llvm here?
				if (cpu_features_seen) {
					cout << "Duplicate cpu features flag" << endl;
					return false;
				}
				cpu_features_seen = true;
				output.cpu_features = option_with_value.values[0];
				break;
			case hemera::arg_parse::JOBS: {
				const std::string value(option_with_value.values[0]);
				if (value.empty() || value.find_first_not_of("0123456789") != std::string::npos || value.size() > 4) {
					cout << "--jobs takes a number, 0 for as many as suit the machine, not " << value << endl;
					return false;
				}
				output.jobs = static_cast<uint32_t>(std::stoul(value));
				break;
			}
			case hemera::arg_parse::CACHE: {
				const std::string value(option_with_value.values[0]);
				if (value.empty()) {
					cout << "--cache takes the folder the build cache is kept in" << endl;
					return false;
				}
				output.cache_folder = std::filesystem::absolute(std::filesystem::path(value));
				break;
			}
			case hemera::arg_parse::INSTALL_PATH:
				if (install_path_seen) {
					cout << "Duplicate install path flag" << endl;
					return false;
				}
				install_path_seen = true;
				output.install_path = std::filesystem::canonical(
					std::filesystem::path(option_with_value.values[0])
				);

				if (!std::filesystem::is_directory(output.install_path)) {
					cout << "Install folder ";
					cout << output.install_path;
					cout << " does not exist!";
					cout << endl;
					return false;
				}
				break;
			case hemera::arg_parse::SETTING:
				for (MyString value : option_with_value.values) {
					const size_t equals = value.find("=");
					if (equals == std::string::npos || equals == 0) {
						cout << "A setting is written name=value, not " << value << endl;
						return false;
					}
					output.settings.emplace_back(std::string(value.substr(0, equals)), std::string(value.substr(equals + 1)));
				}
				break;
			case hemera::arg_parse::OVERLAY:
				for (MyString value : option_with_value.values) {
					const size_t equals = value.find("=");
					if (equals == std::string::npos || equals == 0 || equals + 1 == value.size()) {
						cout << "An overlay is written path=file, not " << value << endl;
						return false;
					}
					output.overlays.emplace_back(overlay_key(std::filesystem::path(std::string(value.substr(0, equals)))),
						std::string(value.substr(equals + 1)));
				}
				break;
			case hemera::arg_parse::INDEX:
				output.index_path = std::string(option_with_value.values[0]);
				break;
			case hemera::arg_parse::TARGETS:
				for (MyString value : option_with_value.values) {
					output.only_targets.emplace_back(value);
				}
				break;
			case hemera::arg_parse::DIAGNOSTICS:
				if (option_with_value.values[0] == "json") {
					output.diagnostics_json = true;
				}
				else if (option_with_value.values[0] != "text") {
					cout << "Diagnostics are printed as text or json, not " << option_with_value.values[0] << endl;
					return false;
				}
				break;
			case hemera::arg_parse::ALLOW_WARNINGS:
			case hemera::arg_parse::DENY_WARNINGS:
				for (MyString value : option_with_value.values) {
					if (!add_warning_patterns(std::string_view(value), option_with_value.option == hemera::arg_parse::ALLOW_WARNINGS
						? output.allowed_warnings : output.denied_warnings)) {
						cout << "A warning is written prefix:code, like hemera:W2001, prefix:* or *, not " << value << endl;
						return false;
					}
				}
				break;
			case hemera::arg_parse::SHOW_INSERTED:
				for (MyString value : option_with_value.values) {
					// The last colon, since a Windows path has one of its own
					const size_t colon = value.rfind(":");
					uint32_t line = 0;
					const bool numbered = colon != std::string::npos && colon > 0 && colon + 1 < value.size()
						&& value.find_first_not_of("0123456789", colon + 1) == std::string::npos;
					if (numbered) {
						line = static_cast<uint32_t>(std::stoul(std::string(value.substr(colon + 1))));
					}
					if (!numbered || line == 0) {
						cout << "Where to show inserted code is written file:line, not " << value << endl;
						return false;
					}
					std::string file(value.substr(0, colon));
					std::replace(file.begin(), file.end(), '\\', '/');
					output.show_inserted.emplace_back(file, line);
				}
				break;
			case hemera::arg_parse::PACKAGE_PATH:
				for (MyString value : option_with_value.values) {

					size_t pos = value.find(":");
					if (pos == std::string::npos) {
						cout << "Trouble understanding package path ";
						cout << value;
						cout << endl;
						return false;
					}

					MyString package_part = value.substr(0, pos);
					MyString path_part = value.substr(pos + 1);

					BuiltinPackage package;
					std::filesystem::path location;

					if (package_name_matches("base", package_part)) {
						package = BuiltinPackage::BASE;
					}
					else if (package_name_matches("std", package_part)) {
						package = BuiltinPackage::STD;
					}
					else if (package_name_matches("user", package_part)) {
						package = BuiltinPackage::USER;
					}
					else if (package_name_matches("vendor", package_part)) {
						package = BuiltinPackage::VENDOR;
					}
					else {
						cout << "Unrecognized builtin package ";
						cout << package_part;
						cout << endl;
						return false;
					}
					if (output.builtin_paths.contains(package)) {
						cout << "Package path for ";
						cout << package_part;
						cout << " already defined!";
						cout << endl;
						return false;
					}
						
					location = std::filesystem::path(path_part);
					
					if (!std::filesystem::is_directory(location)) {
						cout << "Package folder ";
						cout << location;
						cout << " does not exist!";
						cout << endl;
						return false;
					}
					location = std::filesystem::canonical(location);
					output.builtin_paths.insert(std::make_pair(package, location));
				}
				break;
			case hemera::arg_parse::CODE_MODEL:
				if (code_model_seen) {
					cout << "Duplicate code model flag" << endl;
					return false;
				}
				code_model_seen = true;
				if (first_arg == "default") {
					output.code_model = TargetCodeModel::Default;
				}
				else if (first_arg == "small") {
					output.code_model = TargetCodeModel::Small;
				}
				else if (first_arg == "kernel") {
					output.code_model = TargetCodeModel::Kernel;
				}
				else if (first_arg == "medium") {
					output.code_model = TargetCodeModel::Medium;
				}
				else if (first_arg == "large") {
					output.code_model = TargetCodeModel::Large;
				}
				else {
					cout << "Unrecognized code model: " << first_arg << endl;
					return false;
				}
				break;
			case hemera::arg_parse::RELOCATION_MODEL:
				if (relocation_model_seen) {
					cout << "Duplicate relocation model flag" << endl;
					return false;
				}
				relocation_model_seen = true;
				if (first_arg == "static") {
					output.relocation_model = TargetRelocationModel::Static;
				}
				else if (first_arg == "pic") {
					output.relocation_model = TargetRelocationModel::PositionIndependent;
				}
				else {
					cout << "Unrecognized relocation model: " << first_arg << endl;
					return false;
				}
				break;
			case hemera::arg_parse::STACK_CHECK:
				if (stack_check_seen) {
					cout << "Duplicate stack check flag" << endl;
					return false;
				}
				stack_check_seen = true;
				if (first_arg == "off") {
					output.stack_check = TargetStackCheck::Off;
				}
				else if (first_arg == "trap") {
					output.stack_check = TargetStackCheck::Trap;
				}
				else if (first_arg == "morestack") {
					output.stack_check = TargetStackCheck::Morestack;
				}
				else {
					cout << "Unrecognized stack check: " << first_arg << endl;
					return false;
				}
				break;
			case hemera::arg_parse::TEST_FILTER:
				output.test_filter = option_with_value.values[0];
				break;
			case hemera::arg_parse::TEST_TAGS:
				output.test_tags = option_with_value.values[0];
				break;
			case hemera::arg_parse::FUZZ:
				output.fuzz = option_with_value.values[0];
				output.test = true;
				output.entry = std::string(TEST_ENTRY);
				break;
			case hemera::arg_parse::FUZZ_FOLDER:
				output.fuzz_folder = option_with_value.values[0];
				break;
			case hemera::arg_parse::TEST_SEED:
			case hemera::arg_parse::TEST_RUNS:
			case hemera::arg_parse::FUZZ_SECONDS:
			case hemera::arg_parse::FUZZ_RUNS:
			case hemera::arg_parse::FUZZ_SEED: {
				// A number, in decimal or after 0x in hexadecimal
				const std::string value(std::string_view(option_with_value.values[0]));
				const bool hex = value.starts_with("0x");
				const char* start = value.data() + (hex ? 2 : 0);
				const char* end = value.data() + value.size();
				uint64_t number = 0;
				const auto [parsed, error] = std::from_chars(start, end, number, hex ? 16 : 10);
				if (start == end || error != std::errc() || parsed != end) {
					const hemera::arg_parse::Option option = option_with_value.option;
					cout << std::format("{} needs a number, like 42 or 0x2a, not {}", hemera::arg_parse::TEST_SEED == option ? "--test-seed"
						: hemera::arg_parse::TEST_RUNS == option ? "--test-runs" : hemera::arg_parse::FUZZ_SECONDS == option ? "--fuzz-seconds"
						: hemera::arg_parse::FUZZ_SEED == option ? "--fuzz-seed" : "--fuzz-runs", value) << endl;
					return false;
				}
				if (hemera::arg_parse::TEST_SEED == option_with_value.option) {
					output.test_seed = number;
					output.test_seeded = true;
				}
				else if (hemera::arg_parse::TEST_RUNS == option_with_value.option) {
					output.test_runs = number;
				}
				else if (hemera::arg_parse::FUZZ_SECONDS == option_with_value.option) {
					output.fuzz_seconds = number;
				}
				else if (hemera::arg_parse::FUZZ_SEED == option_with_value.option) {
					output.fuzz_seed = number;
				}
				else {
					output.fuzz_runs = number;
				}
				break;
			}
			case hemera::arg_parse::ENTRY:
				if (entry_seen) {
					cout << "Duplicate entry flag" << endl;
					return false;
				}
				entry_seen = true;
				output.entry = option_with_value.values[0];
				break;
			case hemera::arg_parse::LINKER_SCRIPT:
				if (linker_script_seen) {
					cout << "Duplicate linker script flag" << endl;
					return false;
				}
				linker_script_seen = true;
				output.linker_script = std::filesystem::path(option_with_value.values[0]);
				if (!std::filesystem::is_regular_file(output.linker_script)) {
					cout << "Linker script " << output.linker_script << " does not exist!" << endl;
					return false;
				}
				output.linker_script = std::filesystem::canonical(output.linker_script);
				break;
			case hemera::arg_parse::LIBRARY_PATH:
				for (MyString value : option_with_value.values) {
					std::filesystem::path folder{ std::string(value) };
					if (!std::filesystem::is_directory(folder)) {
						cout << "Library path " << folder << " is not a folder!" << endl;
						return false;
					}
					output.library_paths.push_back(std::filesystem::canonical(folder));
				}
				break;
			case hemera::arg_parse::SYSROOT:
				output.sysroot = std::filesystem::path(option_with_value.values[0]);
				if (!std::filesystem::is_directory(output.sysroot)) {
					cout << "Sysroot " << output.sysroot << " is not a folder!" << endl;
					return false;
				}
				output.sysroot = std::filesystem::canonical(output.sysroot);
				break;
			case hemera::arg_parse::DEBUG_INFO:
			case hemera::arg_parse::GENERATE_ALL:
			case hemera::arg_parse::VALGRIND_SECRETS:
			case hemera::arg_parse::TIME_PHASES:
			case hemera::arg_parse::NO_CACHE:
			case hemera::arg_parse::NO_DOCUMENTATION_CHECKS:
			case hemera::arg_parse::TEST:
			case hemera::arg_parse::NO_RED_ZONE:
			case hemera::arg_parse::ADDRESS_ZERO_IS_MEMORY:
			case hemera::arg_parse::CONTROL_FLOW_INTEGRITY:
			case hemera::arg_parse::MODEL_CHECKED:
			case hemera::arg_parse::ALLOW_RUN:
			case hemera::arg_parse::NO_STARTUP_CODE:
			case hemera::arg_parse::HELP:
			case hemera::arg_parse::LIST:
			case hemera::arg_parse::O0:
			case hemera::arg_parse::O1:
			case hemera::arg_parse::O2:
			case hemera::arg_parse::O3:
			case hemera::arg_parse::STOP_BEFORE_LOWERING:
			case hemera::arg_parse::STOP_BEFORE_ASSEMBLY:
			case hemera::arg_parse::STOP_BEFORE_LINK:
			case hemera::arg_parse::CHECK:
			case hemera::arg_parse::VERSION:
				break;
			case hemera::arg_parse::OUTPUT:
				output.output_name = option_with_value.values[0];
				break;
			}
		}

		/*
		 * The object format and environment follow the OS, unless they're given (docs/compilation.md, Linking). A
		 * RISC-V UEFI application is linked as an ELF, then made into its image
		 */
		if (os_seen && !object_format_seen) {
			output.object_format = OSType::Win32 == output.os || (OSType::UEFI == output.os && ArchType::riscv64 != output.architecture)
				? ObjectFormatType::COFF
				: OSType::Darwin == output.os || OSType::MacOSX == output.os ? ObjectFormatType::MachO
				: ObjectFormatType::ELF;
		}
		if (os_seen && !environment_seen && OSType::Win32 != output.os) {
			output.environment = EnvironmentType::UnknownEnvironment;
		}
		if (os_seen && !vendor_seen && OSType::Win32 != output.os) {
			output.vendor = VendorType::UnknownVendor;
		}

		if (!install_path_seen) {
			output.install_path = default_install_path();
		}
		// A run of hemera reuses what it built before, unless it's asked not to (docs/compilation.md, The Build Cache)
		output.use_cache = !no_cache;

		if (output.output_name == "") {
			//NOTE(ches) Folder, file without extension, I don't care.
			std::string last_folderish = output.input.filename().stem().string();
			output.output_name = last_folderish;
		}
		output.output_name = output_stem(output.output_name, output.os, output.typed_library);

		if (!output.builtin_paths.contains(BuiltinPackage::BASE)) {
			output.builtin_paths.insert(std::make_pair(BuiltinPackage::BASE, 
				output.install_path / "base"));
		}
		if (!output.builtin_paths.contains(BuiltinPackage::STD)) {
			output.builtin_paths.insert(std::make_pair(BuiltinPackage::STD,
				output.install_path / "std"));
		}
		if (!output.builtin_paths.contains(BuiltinPackage::USER)) {
			output.builtin_paths.insert(std::make_pair(BuiltinPackage::USER,
				output.install_path / "user"));
		}
		if (!output.builtin_paths.contains(BuiltinPackage::VENDOR)) {
			output.builtin_paths.insert(std::make_pair(BuiltinPackage::VENDOR,
				output.install_path / "vendor"));
		}

		return true;
	}
}
