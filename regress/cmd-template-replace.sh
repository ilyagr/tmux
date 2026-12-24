#!/bin/sh

. ./regress-common.inc

# Exercise cmd_template_replace through command-prompt, which passes prompt
# input as argv to args_make_commands. This covers the quoting modes, indexed
# replacements, and cases where replacements are intentionally not made.

PATH=/bin:/usr/bin
TERM=screen
LC_ALL=C.UTF-8
LANG=C.UTF-8
export TERM LC_ALL LANG

. ./regress-common.inc

[ -z "$TEST_TMUX" ] && TEST_TMUX=$(readlink -f ../tmux)
TMP=$(test_tmpdir) || exit 1
TMUX_TMPDIR="$TMP"
export TMUX_TMPDIR

OUT="$TEST_TMUX -LtestA$$ -f/dev/null"
IN="$TEST_TMUX -LtestB$$ -f/dev/null"

cleanup()
{
	stop_server $OUT || exit 1
	stop_server $IN || exit 1
	rm -rf "$TMP"
}
trap cleanup EXIT

fail()
{
	echo "[FAIL] $1"
	exit 1
}

wait_option()
{
	wait_for_output "$2" $IN show -gqv "$1" ||
		fail "expected $1 to be '$2'"
}

accept_prompt()
{
	key=$1
	value=$2

	$OUT send-keys "$key" || exit 1
	$OUT send-keys -l "$value" || exit 1
	$OUT send-keys Enter || exit 1
}

accept_two_prompts()
{
	key=$1
	first=$2
	second=$3

	$OUT send-keys "$key" || exit 1
	$OUT send-keys -l "$first" || exit 1
	$OUT send-keys Enter || exit 1
	$OUT send-keys -l "$second" || exit 1
	$OUT send-keys Enter || exit 1
}

reset_options()
{
	for option in \
	    @r @first @second @plain @raw_tail @one @two @two_again \
	    @double_index @marker; do
		$IN set -g "$option" SENTINEL || exit 1
	done
	$IN set -g @marker unchanged || exit 1
}

$IN new -d -x80 -y24 "sh -c 'exec sleep 1000'" || exit 1
$IN set -g status on || exit 1
$IN set -g status-keys emacs || exit 1
$IN set -g window-size manual || exit 1

$IN bind -n M-s command-prompt -p '(single)' "set -g @r '%%'" ||
	exit 1
$IN bind -n M-f command-prompt -p '(first)' \
	"set -g @first '%%' ; set -g @second '%%'" ||
	exit 1
$IN bind -n M-d command-prompt -p '(double)' 'set -g @r "%%%"' ||
	exit 1
$IN bind -n M-r command-prompt -p '(raw)' "set -g @r %1" ||
	exit 1
$IN bind -n M-a command-prompt -p '(all)' \
	"set -g @first %1 ; set -g @second %1" ||
	exit 1
$IN bind -n M-m command-prompt -p 'one,two' \
	"set -g @one %1 ; set -g @two %2 ; set -g @two_again %2" ||
	exit 1
$IN bind -n M-i command-prompt -p 'one,two' 'set -g @double_index "%2%"' ||
	exit 1
$IN bind -n M-n command-prompt -p '(none)' \
	"set -g @plain no-template-markers" ||
	exit 1
$IN bind -n M-q command-prompt -p '(in double)' 'set -g @r "%%"' ||
	exit 1
$IN bind -n M-o command-prompt -p '(mixed)' \
	"set -g @r \"it's '%%'\"" ||
	exit 1

# The arguments of commands in {} have already been parsed and are not parsed
# again after the replacement, unless the argument is itself a command.
cat >"$TMP/bindings.conf" <<'EOF' || exit 1
bind -n M-b command-prompt -p '(braces)' { set -g @r '%%' }
bind -n M-v command-prompt -p '(braces double)' { set -g @r "x%%y" }
bind -n M-u command-prompt -p '(braces unquoted)' { set -g @r %% }
bind -n M-w command-prompt -p '(braces nested)' {
	if-shell -F 1 "set -g @r '%%'"
}
EOF
$IN source-file "$TMP/bindings.conf" || exit 1

$OUT new -d -x80 -y24 || exit 1
$OUT set -g status off || exit 1
$OUT set -g window-size manual || exit 1
$OUT send-keys -l "$IN attach" || exit 1
$OUT send-keys Enter || exit 1
wait_for_clients 1 $IN || fail "inner client did not attach"

reset_options

# %% is for templates already inside single quotes. A single quote in the
# replacement must stay data and must not close the surrounding quotes.
payload="can't ; set -g @marker changed ; done"
accept_prompt M-s "$payload"
wait_option @r "$payload"
wait_option @marker unchanged

# Inside double quotes a single quote is not special, so it is not escaped.
reset_options
accept_prompt M-q "$payload"
wait_option @r "$payload"
wait_option @marker unchanged
reset_options
accept_prompt M-o "$payload"
wait_option @r "it's '$payload'"
wait_option @marker unchanged

# Nor is it special in {}, whichever quotes were used.
for key in M-b M-u; do
	reset_options
	accept_prompt "$key" "$payload"
	wait_option @r "$payload"
	wait_option @marker unchanged
done
reset_options
accept_prompt M-v "$payload"
wait_option @r "x${payload}y"
wait_option @marker unchanged

# But it is if the argument in {} is another command with its own quotes.
reset_options
accept_prompt M-w "$payload"
wait_option @r "$payload"
wait_option @marker unchanged

# A chooser turns a command in {} back into a string and parses it again.
$IN set-buffer -b "it's" data || exit 1
for template in "{ set -g @r '%%' }" "\"set -g @r '%%'\""; do
	reset_options
	echo "choose-buffer -N $template" >"$TMP/choose.conf" || exit 1
	$IN source-file "$TMP/choose.conf" || exit 1
	wait_for_output 1 $IN display-message -p '#{pane_in_mode}' ||
		fail "choose-buffer did not start"
	$OUT send-keys Enter || exit 1
	wait_option @r "it's"
	wait_for_output 0 $IN display-message -p '#{pane_in_mode}' ||
		fail "choose-buffer did not exit"
done

# The default bindings use '%%' in {}.
$OUT send-keys C-b , C-u || exit 1
$OUT send-keys -l "it's" || exit 1
$OUT send-keys Enter || exit 1
wait_for_output "it's" $IN display-message -p '#{window_name}' ||
	fail "window was not renamed to it's"

# Only the first %% is replaced.
reset_options
payload="first'value"
accept_prompt M-f "$payload"
wait_option @first "$payload"
wait_option @second %%

# %%% keeps the previous double-quote escaping behaviour.
reset_options
payload='a"$;~\z'
accept_prompt M-d "$payload"
wait_option @r "$payload"

# %1 is intentionally left raw as an escape hatch.
reset_options
$IN set -g @raw_tail unchanged || exit 1
accept_prompt M-r 'raw ; set -g @raw_tail yes'
wait_option @r raw
wait_option @raw_tail yes

# All instances of %1 are replaced.
reset_options
accept_prompt M-a repeat
wait_option @first repeat
wait_option @second repeat

# %1 and %2 select different prompt values, and all instances of %2 are
# replaced.
reset_options
accept_two_prompts M-m one two
wait_option @one one
wait_option @two two
wait_option @two_again two

# %idx% uses double-quote escaping for indexed replacements.
reset_options
payload='b"$;~\y'
accept_two_prompts M-i ignored "$payload"
wait_option @double_index "$payload"

# A template without replacement markers is left alone.
reset_options
accept_prompt M-n 'unused ; set -g @marker changed'
wait_option @plain no-template-markers
wait_option @marker unchanged

exit 0
