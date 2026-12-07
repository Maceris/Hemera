#pragma once

#include "memory/allocator.h"
#include "cmd_line/arg_parsing.h"
#include "cmd_line/options.h"

#include <span>
#include <string_view>
#include <vector>

namespace hemera {

	hemera::Options* handle_command_line(int argc, char* argv[], Allocator<> main_alloc, bool* all_fine);
	void print_command_line_help();
	void print_command_line_version();
	void print_command_line_arg_list(const MyString& value);
	// The categories --list takes, each also the long name of the flag its names are given to
	std::vector<std::string_view> list_categories();
	// The names --list prints for a category, in lowercase; empty for a category it doesn't know
	std::span<const char* const> listed_names(std::string_view category);
	bool process_command_line_args(const arg_parse::UnprocessedOptions& input,
		hemera::Options& output);
}
