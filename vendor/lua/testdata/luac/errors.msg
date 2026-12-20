unfinished_string	unfinished_string.lua:1: unfinished string near '"abc'
unfinished_long_string	unfinished_long_string.lua:3: unfinished long string (starting at line 1) near <eof>
unfinished_long_comment	unfinished_long_comment.lua:4: unfinished long comment (starting at line 2) near <eof>
invalid_long_delimiter	invalid_long_delimiter.lua:1: invalid long string delimiter near '[='
malformed_number_letter	malformed_number_letter.lua:1: malformed number near '3x'
malformed_number_hex	malformed_number_hex.lua:1: malformed number near '0x'
malformed_number_exponent	malformed_number_exponent.lua:1: malformed number near '1e+'
malformed_number_dots	malformed_number_dots.lua:1: malformed number near '1..2'
malformed_number_hex_float	malformed_number_hex_float.lua:1: malformed number near '0x1.8pz'
invalid_escape	invalid_escape.lua:1: invalid escape sequence near '"a\q'
decimal_escape_too_large	decimal_escape_too_large.lua:1: decimal escape too large near '"\256"'
hex_escape_digit	hex_escape_digit.lua:1: hexadecimal digit expected near '"\xZ'
utf8_escape_too_large	utf8_escape_too_large.lua:1: UTF-8 value too large near '"\u{80000000'
utf8_escape_no_close	utf8_escape_no_close.lua:1: missing '}' near '"\u{12"'
utf8_escape_no_open	utf8_escape_no_open.lua:1: missing '{' near '"\u1'
unexpected_at	unexpected_at.lua:1: unexpected symbol near '@'
unexpected_dollar	unexpected_dollar.lua:1: <name> expected near '$'
unexpected_backquote	unexpected_backquote.lua:1: unexpected symbol near '`'
bad_tilde_equals	bad_tilde_equals.lua:1: unexpected symbol near '='
double_equals	double_equals.lua:1: unexpected symbol near '='
local_function_no_name	local_function_no_name.lua:2: <name> expected near <eof>
if_no_end	if_no_end.lua:2: 'end' expected (to close 'if' at line 1) near <eof>
if_no_end_far	if_no_end_far.lua:5: 'end' expected (to close 'if' at line 1) near <eof>
call_unclosed	call_unclosed.lua:2: unexpected symbol near <eof>
constructor_unclosed	constructor_unclosed.lua:2: '}' expected (to close '{' at line 1) near <eof>
for_no_comma	for_no_comma.lua:1: ',' expected near 'do'
for_no_equals	for_no_equals.lua:1: '=' or 'in' expected near 'do'
goto_no_label	goto_no_label.lua:1: no visible label 'nowhere' for <goto> at line 1
label_twice	label_twice.lua:1: label 'a' already defined on line 1
break_outside_loop	break_outside_loop.lua:2: break outside loop near 'break'
unknown_attribute	unknown_attribute.lua:1: unknown attribute 'foo'
assign_to_const	assign_to_const.lua:2: attempt to assign to const variable 'x'
assign_to_const_upvalue	assign_to_const_upvalue.lua:2: attempt to assign to const variable 'x'
two_close_variables	two_close_variables.lua:1: multiple to-be-closed variables in local list
vararg_outside_vararg	vararg_outside_vararg.lua:1: cannot use '...' outside a vararg function near '...'
statement_after_return	statement_after_return.lua:2: <eof> expected near 'x'
method_assigned	method_assigned.lua:1: function arguments expected near '='
expression_statement	expression_statement.lua:2: '=' expected near <eof>
parenthesized_statement	parenthesized_statement.lua:2: syntax error near <eof>
number_statement	number_statement.lua:1: unexpected symbol near '1'
concat_unfinished	concat_unfinished.lua:2: unexpected symbol near <eof>
while_no_end	while_no_end.lua:3: 'end' expected (to close 'while' at line 1) near <eof>
repeat_no_until	repeat_no_until.lua:2: 'until' expected (to close 'repeat' at line 1) near <eof>
method_then_field	method_then_field.lua:1: '(' expected near '.'
end_too_many	end_too_many.lua:1: <eof> expected near 'end'
function_no_parameters	function_no_parameters.lua:2: '(' expected near <eof>
local_number	local_number.lua:1: <name> expected near '1'
goto_into_local_scope	goto_into_local_scope.lua:4: <goto l> at line 1 jumps into the scope of 'a'
global_undeclared	global_undeclared.lua:3: variable 'y' not declared
global_const_assigned	global_const_assigned.lua:2: attempt to assign to const variable 'x'
global_star_const	global_star_const.lua:2: attempt to assign to const variable 'x'
named_vararg_assigned	named_vararg_assigned.lua:2: unexpected symbol near '...'
bad_parameter	bad_parameter.lua:1: <name> or '...' expected near '1'
attrib_on_global_function	attrib_on_global_function.lua:1: <name> expected near '<'
too_many_locals	too_many_locals.lua:2: too many local variables (limit is 200) in main function near <eof>
too_many_upvalues	too_many_upvalues.lua:4: too many upvalues (limit is 255) in function at line 4 near ','
too_many_registers	too_many_registers.lua:1: too many registers (limit is 255) in main function near '1'
nested_parentheses	C stack overflow
nested_blocks	C stack overflow
nested_functions	C stack overflow
nested_tables	C stack overflow
long_assignment	C stack overflow
