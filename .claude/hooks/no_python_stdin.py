"""
PreToolUse hook for Bash and PowerShell: refuses a command that runs Python reading its script from standard input,
as `python -`, `python -I -`, `py -3 -`, or Python with no script at all fed by a pipe, a heredoc or `<`. Such a
command waits on input that never comes and hangs the tool. Write the script to a file and run `python -I file.py`.

Input: the hook's JSON on stdin, with tool_input.command. Exit 2 with a message on stderr refuses the call; exit 0
lets it run, as does input this script can't read.
"""
import json
import re
import sys

PYTHON = re.compile(r'^(?:.*[/\\])?(?:python(?:3(?:\.\d+)?)?|py)(?:\.exe)?$', re.IGNORECASE)
# Options whose value is the next word
TAKES_VALUE = {'-W', '-X', '-Q'}
# Words that end the command, leaving Python reading standard input
ENDS = {'|', '||', '&&', ';', '&', ')', '<', '<<', '<<<'}
TOKEN = re.compile(r'''"(?:\\.|[^"\\])*"|'[^']*'|<<<|<<-?|\|\||&&|[|;&()<>]|[^\s|;&()<>"']+''')


def reads_stdin(command):
    words = TOKEN.findall(command)
    for at, word in enumerate(words):
        if not PYTHON.match(word.strip('"\'')):
            continue
        # Only where a command starts: the first word, or after a separator
        if at > 0 and words[at - 1] not in {'|', '||', '&&', ';', '&', '(', '$(', '`'} \
                and not words[at - 1].endswith('$('):
            continue
        i = at + 1
        while i < len(words):
            w = words[i]
            if w == '-':
                return True
            if w in ENDS or w.startswith('<'):
                return True
            if w in {'-c', '-m'} or w.startswith('-c') or w.startswith('-m'):
                break  # code given inline, or a module: not stdin
            if w.startswith('-') and len(w) > 1:
                i += 2 if w in TAKES_VALUE else 1
                continue
            break  # a script file
        else:
            return True  # nothing after the options: Python reads stdin
    return False


def main():
    try:
        payload = json.load(sys.stdin)
        command = payload.get('tool_input', {}).get('command', '')
    except Exception:
        return 0
    if isinstance(command, str) and reads_stdin(command):
        sys.stderr.write('Refused: this runs Python with its script on standard input (python -, a pipe, a heredoc '
                         'or <), which hangs. Write the script to a file and run python -I file.py.\n')
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main())
