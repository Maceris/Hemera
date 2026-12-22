#pragma once

#include <initializer_list>
#include <string_view>

#include "lexer/token.h"
#include "parser/ast_types.h"

namespace hemera::parser {

	struct ParserState {
		size_t current = 0;
		MyVector<Token>& tokens;
		Allocator<ast::Node> node_alloc;
		std::string_view file_path;
		// Where #code quotes' trees go, or null to leave them out
		ast::QuoteTable* quotes;
		bool has_errors;
		const char _padding[7] = { 0 };
		// The errors reported, and the token the last one was at: a second error there isn't reported, as it follows from the first
		size_t errors = 0;
		size_t last_error_at = SIZE_MAX;
		/*
		 * The token the statement being parsed in a block starts at: an operator before it, ending the line above, is the
		 * last statement's, whose operand was missing, so it can't make this statement's first token an operand of its own
		 */
		size_t statement_start = 0;
		// Whether each #release is written out as the defer it stands for (file's write_releases)
		bool write_releases = false;

		ParserState(std::string_view file_path, MyVector<Token>& tokens,
			Allocator<ast::Node> node_alloc, ast::QuoteTable* quotes = nullptr);
		ParserState(const ParserState&);
		ParserState(ParserState&&) = delete;
		ParserState& operator=(const ParserState&) = delete;
		ParserState& operator=(ParserState&&) = delete;
		~ParserState();
	};

	struct ExprResult {
		bool success;
		char _padding[7] = { 0 };
		ast::Node* result;

		ExprResult(bool success = true, ast::Node* result = nullptr);
		ExprResult(const ExprResult&);
		ExprResult(ExprResult&&);
		ExprResult& operator=(const ExprResult&);
		ExprResult& operator=(ExprResult&&);
		~ExprResult();
	};

	ast::Node& next_as_node(ParserState* state, ast::NodeType type, ast::Node* parent = nullptr);
	bool accept(ParserState* state, TokenType token, ast::NodeType type, ast::Node& parent);
	bool expect(ParserState* state, TokenType token);
	
	bool skip(ParserState* state, TokenType token);

	/*
	 * A file's tree. The trees of #code quotes in it go in quotes, if it's given.
	 *
	 * An error doesn't end it: the parser reports it, skips to where it can go on, and does. A statement with an error is
	 * skipped to the next line at its own depth, and a top-level declaration or import with one to the next line that
	 * starts one at the start of a line. A top-level item with an error anywhere in it, a statement's included, is an ERROR
	 * node holding what was made of it, which the compiler doesn't check. A block still open at the file's end is closed
	 * before the first declaration at the start of a line in it, as that's where a } went missing.
	 *
	 * With write_releases, each local marked #release is followed by the statement the mark stands for, and each
	 * parameter's is the first of its function's body: defer compiler.release(name), whose callee is one name,
	 * ast::RELEASE_CALL, found whatever the file imports. The compiler asks for them; what prints a tree doesn't, as they
	 * aren't in the source.
	 */
	ast::Node* file(std::string_view file_path, MyVector<Token>& tokens, Allocator<ast::Node> node_alloc,
		ast::QuoteTable* quotes = nullptr, bool write_releases = false);
	bool package_statement(ParserState* state, ast::Node& parent);
	bool imports(ParserState* state, ast::Node& parent);
	bool top_level_block(ParserState* state, ast::Node& parent);
	bool import(ParserState* state, ast::Node& parent);
	bool const_definitions(ParserState* state, ast::Node& parent);
	bool any_definition(ParserState* state, ast::Node& parent);
	bool const_definition_rhs(ParserState* state, ast::Node& parent);
	bool mut_definition_rhs(ParserState* state, ast::Node& parent);
	ExprResult directive_with_arguments(ParserState* state, ast::Node* parent);
	ExprResult declaration(ParserState* state, ast::Node& parent);
	ExprResult definition_after_names(ParserState* state, ast::Node& parent, ast::Node& names);
	bool decl_rhs(ParserState* state, ast::Node& parent);
	bool function_decl(ParserState* state, ast::Node& parent);
	bool struct_decl(ParserState* state, ast::Node& parent);
	bool union_decl(ParserState* state, ast::Node& parent);
	bool enum_decl(ParserState* state, ast::Node& parent);
	ExprResult type(ParserState* state);
	ExprResult simple_type(ParserState* state);
	ExprResult complicated_type(ParserState* state);
	bool array_dimension(ParserState* state, ast::Node& parent);
	ExprResult function_signature(ParserState* state);
	bool function_parameter_list(ParserState* state, ast::Node& parent);
	bool function_output_list(ParserState* state, ast::Node& parent);
	bool default_value(ParserState* state, ast::Node& parent);
	bool statement(ParserState* state, ast::Node& parent);
	ExprResult block(ParserState* state);
	bool expression(ParserState* state, ast::Node& parent);
	ExprResult expression_with_result(ParserState* state, bool ignore_lists);
	bool expression_without_result(ParserState* state, ast::Node& parent);
	bool literal(ParserState* state, ast::Node& parent);
	bool struct_body(ParserState* state, ast::Node& parent);
	bool struct_member(ParserState* state, ast::Node& parent);
	bool union_body(ParserState* state, ast::Node& parent);
	bool enum_body(ParserState* state, ast::Node& parent);
	bool generic_tag(ParserState* state, ast::Node& parent, bool is_declaration);
	ExprResult assign_target(ParserState* state, bool ignore_lists);
	ExprResult expr_lvl_1(ParserState* state, bool ignore_lists);
	ExprResult expr_lvl_2(ParserState* state, bool ignore_lists);
	ExprResult expr_lvl_3(ParserState* state);
	ExprResult expr_lvl_4(ParserState* state);
	ExprResult expr_lvl_5(ParserState* state);
	ExprResult expr_tests(ParserState* state);
	ExprResult expr_lvl_6(ParserState* state);
	ExprResult expr_lvl_7(ParserState* state);
	ExprResult expr_lvl_8(ParserState* state);
	ExprResult expr_lvl_9(ParserState* state);
	ExprResult expr_lvl_10(ParserState* state);
	ExprResult expr_lvl_11(ParserState* state);
	ExprResult slice_index(ParserState* state);
	bool postfix_operations(ParserState* state, ast::Node& target);
	ExprResult location(ParserState* state);
	ExprResult struct_literal(ParserState* state);
	ExprResult array_literal(ParserState* state);
	bool is_typed_literal(ParserState* state, TokenType open);
	bool literal_type(ParserState* state, ast::Node& literal, bool is_array);
	bool function_call(ParserState* state, ast::Node& parent);
	bool function_call_input_list(ParserState* state, ast::Node& parent);
	ExprResult compute_expression(ParserState* state);
	ExprResult cast_expression(ParserState* state);
	ExprResult code_quote(ParserState* state, ast::Node& quote);
	ExprResult insert_operand(ParserState* state);
	bool insert_item(ParserState* state, ast::Node& parent);
	bool inserted_name_definition(ParserState* state, ast::Node& parent, ast::Node& insert);
	bool match_arms(ParserState* state, ast::Node& cases);
	bool switch_cases(ParserState* state, ast::Node& cases);
	ExprResult if_expression(ParserState* state);
	bool for_loop(ParserState* state, ast::Node& parent);
	bool loop(ParserState* state, ast::Node& parent);
	bool push_context(ParserState* state, ast::Node& parent);
	ExprResult enum_shorthand(ParserState* state);
	bool switch_statement(ParserState* state, ast::Node& parent);
	bool switch_entry(ParserState* state, ast::Node& parent);
	ExprResult match_expression(ParserState* state);
	ExprResult match_entry(ParserState* state);

}
