#pragma once
#if 0
// This is not a "real" source code file, but turned into source code.
// We include it in the project, so that we can see it in editors.
// Please don't #include this header in source files.
// Blank lines, lines starting with # and // are ignored.

// E1000-E1999 File/system
E1000,Failed to open file
// E2000-E2999 Lexer
E2001,Backslash at end of input
E2002,Carriage return without a newline
E2003,Invalid character in character literal
E2004,Invalid character in string literal
E2005,Unexpected end of file
E2006,Unrecognized character
E2007,Line too long
E2008,Invalid UTF-8
E2009,Bidirectional control character
E2010,Invalid Unicode escape
E2011,Name not in NFKC
E2012,Character literal not one byte
// E3000-E3999 Parser
E3001,Missing package statement
E3002,Missing package name
E3003,Missing import name
E3004,Missing import location after from
E3005,Missing alias name after as
E3006,Expected a value for definition
E3007,Expected a constant definition
E3008,Expected parenthesis around function in list
E3009,Expected an identifier
E3010,Expected a colon after identifier
E3011,Expected opening bracket
E3012,Expected closing bracket
E3013,Expected function keyword
E3014,Expected opening parenthesis
E3015,Expected closing parenthesis
E3016,Expected a type
E3017,Unexpected token
E3018,Expected an opening brace
E3019,Expected a closing brace
E3020,Unexpected directive
E3021,Unused error
E3022,Expected a comma or end of list
E3023,Expected a struct definition
E3024,Expected assignment
E3025,Expected the keyword in
E3026,Expected a loop
E3027,Expected a colon after switch case value(s)
E3028,Expected a value for start of range
E3029,Expected a value for end of range
E3030,Expected a dot before or after identifier, plain identifiers are not allowed in switches
E3031,Expected a double arrow after match value(s)
E3032,Expected case before match value(s)
E3033,Expected alias after distinct
E3034,Malformed documentation comment
// E4000-E4999 Lowering to MLIR and compile time execution
E4000,Failed to open file
E4001,Unexpected node type
E4002,Unexpected directive
E4003,Invalid function definition
E4004,Incorrect number of return values
E4005,Could not find package
E4006,Inconsistent package name within a folder
E4007,Circular dependency
E4008,Undeclared name
E4009,Duplicate declaration
E4010,Not a compile-time constant
E4011,Compilation can't continue
E4012,Ambiguous name
E4013,Not a type
E4014,Invalid type
E4015,Type mismatch
E4016,Can't assign
E4017,Unknown member
E4018,Wrong arguments
E4019,Missing return
E4020,Invalid operation
E4021,Not callable
E4022,Not inside a loop
E4023,Can't bind generic parameter
E4024,Not supported yet
E4025,Unreachable code
E4026,Match not exhaustive
E4027,No context
E4028,Can't read file
E4029,Compile-time code failed
E4030,Pointer into the stack escapes
E4031,Index not proven in bounds
E4032,Constraint not satisfied
E4033,Not promised by constraints
E4034,Format string doesn't fit its values
E4035,Owner not released or moved
E4036,Thread-bound value given to another thread
E4037,Secret used where it could leak
E4038,Default differs from the stated type
E4039,Invalid macro call
E4040,Relative pointer not in place
E4041,Documentation doesn't match its declaration
E4042,Invalid import location
E4043,Import name doesn't match the package
E4044,Reserved package name
E4045,Denied warning
E4046,Invalid warning list
E4047,Unknown build target
E4048,Field bound not kept
// E5000-E5999 Lowering MLIR to LLVM IR
E5000,Unsupported target
E5001,Building code gen pipeline failed
E5002,Code generation not supported yet
E5003,Lowering failed
E5004,No entry point
// E6000-E6999 Assembling LLVM IR
E6000,Can't write the output
E6001,Stack frame too large
// E7000-E7999 Linking errors
E7000,Failed to run linker
E7001,Failed to delete object file

#endif
