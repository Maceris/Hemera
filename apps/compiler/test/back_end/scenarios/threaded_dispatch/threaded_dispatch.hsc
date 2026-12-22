/*
 * #threaded_dispatch (docs/directives.md): an interpreter's loop runs the same with the directive as without. Programs
 * made at random go through two copies of one, with all a dispatch has to get right: values that change in some cases
 * and not others, cases that jump, continue, leave the loop or do nothing, an operation no case names, and a rare
 * branch on the way to the switch that comes back. Run with hemera --test.
 */

package threaded_dispatch

import intrinsics from "base:intrinsics"
import testing from "std:testing"

Operation :: enum #backed_by(u8) {
    Load,
    Move,
    Add,
    Subtract,
    Multiply,
    Xor,
    Jump,
    Jump_If_Odd,
    Trap,
    Sum,
    Stop,
    Nothing,
    Unknown,
    Unknown_Too,
}

Instruction :: struct {
    operation : Operation,
    a : u8,
    b : u16,
}

Outcome :: struct {
    registers : i64[8],
    steps     : u32,
    calls     : u32,
    unknown   : u32,
    pc        : usize,
    stopped   : bool,
}

hook #no_inline :: fn(registers : ptr[mut i64[8]], pc : usize) -> u32 {
    registers[pc & 7] += cast[i64](pc)
    return 1
}

run_plain :: fn(program : Instruction[], budget : u32) -> Outcome {
    outcome : Outcome
    registers : i64[8]
    pc : usize = 0
    steps : u32 = 0
    calls : u32 = 0
    trap := false
    loop {
        // Rare, so a branch off the dispatch that comes back to it, like an interpreter's hooks
        if intrinsics.unlikely(trap) {
            calls += hook(&registers, pc)
            trap = false
        }
        if pc >= program.count || steps >= budget {
            break
        }
        i :: program[pc]
        pc += 1
        steps += 1
        a :: cast[usize](i.a & 7)
        b :: cast[usize](i.b & 7)
        switch i.operation {
            case .Load: registers[a] = cast[i64](i.b)
            case .Move: registers[a] = registers[b]
            case .Add: registers[a] += registers[b]
            case .Subtract: registers[a] -= registers[b]
            case .Multiply: registers[a] = (registers[a] * registers[b]) & 0xffffff
            case .Xor: registers[a] ~= registers[b]
            case .Jump:
                pc = cast[usize](i.b) % (program.count + 1)
                continue
            case .Jump_If_Odd:
                if registers[a] & 1 == 0 {
                    continue
                }
                pc = cast[usize](i.b) % (program.count + 1)
            case .Trap: trap = true
            case .Sum:
                for each in registers {
                    registers[a] = (registers[a] + each) & 0xffffff
                }
            case .Stop:
                outcome.stopped = true
                break 2
            case .Nothing: {}
            // Two operations past these go here, as an opcode a program shouldn't have would
            case _: outcome.unknown += 1
        }
    }
    outcome.registers = registers
    outcome.steps = steps
    outcome.calls = calls
    outcome.pc = pc
    return outcome
}

run_threaded #threaded_dispatch :: fn(program : Instruction[], budget : u32) -> Outcome {
    outcome : Outcome
    registers : i64[8]
    pc : usize = 0
    steps : u32 = 0
    calls : u32 = 0
    trap := false
    loop {
        // Rare, so a branch off the dispatch that comes back to it, like an interpreter's hooks
        if intrinsics.unlikely(trap) {
            calls += hook(&registers, pc)
            trap = false
        }
        if pc >= program.count || steps >= budget {
            break
        }
        i :: program[pc]
        pc += 1
        steps += 1
        a :: cast[usize](i.a & 7)
        b :: cast[usize](i.b & 7)
        switch i.operation {
            case .Load: registers[a] = cast[i64](i.b)
            case .Move: registers[a] = registers[b]
            case .Add: registers[a] += registers[b]
            case .Subtract: registers[a] -= registers[b]
            case .Multiply: registers[a] = (registers[a] * registers[b]) & 0xffffff
            case .Xor: registers[a] ~= registers[b]
            case .Jump:
                pc = cast[usize](i.b) % (program.count + 1)
                continue
            case .Jump_If_Odd:
                if registers[a] & 1 == 0 {
                    continue
                }
                pc = cast[usize](i.b) % (program.count + 1)
            case .Trap: trap = true
            case .Sum:
                for each in registers {
                    registers[a] = (registers[a] + each) & 0xffffff
                }
            case .Stop:
                outcome.stopped = true
                break 2
            case .Nothing: {}
            // Two operations past these go here, as an opcode a program shouldn't have would
            case _: outcome.unknown += 1
        }
    }
    outcome.registers = registers
    outcome.steps = steps
    outcome.calls = calls
    outcome.pc = pc
    return outcome
}

// Cases from 100, and with gaps, so what's between and past them has to go to the default
walk_plain :: fn(codes : i32[]) -> i64 {
    total : i64 = 0
    for code in codes {
        switch code {
            case 100: total += 1
            case 101: total *= 3
            case 103: total -= 5
            case 104: total ~= 21
            case 107: total += cast[i64](code) + 2
            case 108: total = total & 0xffff
            case 109: {}
            case 112, 113: total += 100
            case 114: total -= total / 2
            case 115: total += 9
            case _: total += 1000
        }
    }
    return total
}

walk_threaded #threaded_dispatch :: fn(codes : i32[]) -> i64 {
    total : i64 = 0
    for code in codes {
        switch code {
            case 100: total += 1
            case 101: total *= 3
            case 103: total -= 5
            case 104: total ~= 21
            case 107: total += cast[i64](code) + 2
            case 108: total = total & 0xffff
            case 109: {}
            case 112, 113: total += 100
            case 114: total -= total / 2
            case 115: total += 9
            case _: total += 1000
        }
    }
    return total
}

// The next of a sequence of numbers that look random, xorshift's
next :: fn(state : ptr[mut u64]) -> u64 {
    state^ ~= state^ << 13
    state^ ~= state^ >> 7
    state^ ~= state^ << 17
    return state^
}

runs_programs_as_without #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    state : u64 = 0x9e3779b97f4a7c15
    stopped : u32 = 0
    calls : u32 = 0
    unknown : u32 = 0
    for round in 0..<2000 {
        program : Instruction[32]
        for &each in program {
            random :: next(&state)
            // Stopping is rarer than the rest, so programs run for a while
            operation := cast[Operation](cast[u8](random % 14))
            each^ = Instruction.{operation, cast[u8]((random >> 8) & 0xff), cast[u16]((random >> 16) & 0xffff)}
        }
        plain :: run_plain(program, 500)
        threaded :: run_threaded(program, 500)
        testing.expect(t, plain == threaded, "a program ran differently threaded")
        stopped += if plain.stopped { 1 } else { 0 }
        calls += plain.calls
        unknown += plain.unknown
    }
    testing.expect(t, stopped > 0 && stopped < 2000, "some programs stop, and some don't")
    testing.expect(t, calls > 0 && unknown > 0, "the rare paths run")
    return .Ok
}

walks_sparse_cases_as_without #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    state : u64 = 88172645463325252
    codes : i32[4096]
    for &each in codes {
        each^ = cast[i32](next(&state) % 24) + 95
    }
    codes[7] = -0x7fff_ffff - 1
    codes[70] = 0x7fff_ffff
    testing.expect_eq(t, walk_threaded(codes), walk_plain(codes), "the same total")
    return .Ok
}
