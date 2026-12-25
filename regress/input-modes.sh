#!/bin/sh

. ./input-common.inc

check_alternate()
{
	actual=$($TMUX display-message -p -t "$1:" '#{alternate_on}')
	if [ "$actual" != "$2" ]; then
		echo "FAIL: $1 alternate_on is $actual, expected $2"
		exit_status=1
	fi
}

start_pane alternate 10 3 'MAIN\033[?1049hALT\033[?1049lZ\n'
check_capture alternate 'MAINZ'

# A full reset (RIS) or send-keys -R also leaves the alternate screen.
start_pane ris 10 3 'MAIN\033[?1049hALT\033cZ\n'
check_capture ris 'Z'
check_alternate ris 0

start_pane resetkeys 10 3 'MAIN\033[?1049hALT'
check_alternate resetkeys 1
$TMUX send-keys -R -t resetkeys: || exit 1
check_alternate resetkeys 0

# It also forgets the cursor saved by 1049h, so a later 1049l leaves the
# cursor where it is.
start_pane riscursor 10 5 'A\nB\nC\033[?1049h\033cX\033[?1049lY'
check_capture riscursor 'XY'
check_cursor riscursor 2,0

# The main screen goes into the history, even if the pane was made smaller
# while in the alternate screen.
lines=$(i=1; while [ $i -le 30 ]; do printf '%s\\n' $i; i=$((i + 1)); done)
start_pane_history shrink 20 10 "$lines\\033[?1049hALT"
$TMUX resize-window -t shrink: -y 5 || exit 1
$TMUX send-keys -R -t shrink: || exit 1
check_alternate shrink 0
$TMUX capture-pane -p -t shrink: -S - -E - | normalize_capture >"$TMP"
printf '%b' "$lines" >"$EXP"
cmp -s "$TMP" "$EXP" || fail shrink

# A reset leaves the alternate screen even if alternate-screen was turned
# off after the pane entered it.
start_pane altoff 10 3 'MAIN\033[?1049hALT'
$TMUX set-option -p -t altoff: alternate-screen off || exit 1
$TMUX send-keys -R -t altoff: || exit 1
check_alternate altoff 0

# alternate-screen also applies to input while the pane is in a mode.
$TMUX set-option -g alternate-screen off || exit 1
$TMUX new-window -t altoff: '' || exit 1
$TMUX copy-mode -t altoff: || exit 1
printf '\033[?1049h' | $TMUX display-message -I -t altoff: || exit 1
check_alternate altoff 0
$TMUX set-option -g alternate-screen on || exit 1

# The main screen also goes into the history if the reset comes while the
# pane is in a mode, and so does a cleared screen.
start_pane_history resetmode 10 4 'MAIN1\nMAIN2\n\033[?1049hALT'
$TMUX copy-mode -t resetmode: || exit 1
$TMUX send-keys -R -t resetmode: || exit 1
$TMUX send-keys -X -t resetmode: cancel || exit 1
check_alternate resetmode 0
$TMUX capture-pane -p -t resetmode: -S - -E - | normalize_capture >"$TMP"
printf 'MAIN1\nMAIN2\n' >"$EXP"
cmp -s "$TMP" "$EXP" || fail resetmode

$TMUX new-window -t resetmode: '' || exit 1
printf 'A\r\nB' | $TMUX display-message -I -t resetmode: || exit 1
$TMUX copy-mode -t resetmode: || exit 1
printf '\033[2J' | $TMUX display-message -I -t resetmode: || exit 1
$TMUX send-keys -X -t resetmode: cancel || exit 1
$TMUX capture-pane -p -t resetmode: -S - -E - | normalize_capture >"$TMP"
printf 'A\nB\n' >"$EXP"
cmp -s "$TMP" "$EXP" || fail clearmode

start_pane osc133 20 12 'xx\033]133;A\007p>\033]133;B\007cmd\nxy\033]133;P;k=s\007more\nxz\033]133;A;k=s\007more\nxw\033]133;P;k=c\007more\nxv\033]133;A;k=c\007more\nzz\033]133;C\007out\033]133;D;7\007\nq\033]133;C\007bad\033]133;D;-1\007\nqq\033]133;C\007big\033]133;D;300\007\nzzz\033]133;C\007ok\033]133;D\007\n'
check_capture osc133 'xxp>cmd
xymore
xzmore
xwmore
xvmore
zzout
qbad
qqbig
zzzok'
check_raw_matches osc133 \
	'L 0 \(0\) flags=START_PROMPT,START_COMMAND\[[0-9a-f]+\].* osc133=2,4,0,0,0' \
	'L 1 \(1\) flags=SECOND_PROMPT\[[0-9a-f]+\].* osc133=2,0,0,0,0' \
	'L 2 \(2\) flags=SECOND_PROMPT\[[0-9a-f]+\].* osc133=2,0,0,0,0' \
	'L 3 \(3\) flags=SECOND_PROMPT\[[0-9a-f]+\].* osc133=2,0,0,0,0' \
	'L 4 \(4\) flags=SECOND_PROMPT\[[0-9a-f]+\].* osc133=2,0,0,0,0' \
	'L 5 \(5\) flags=START_OUTPUT,END_OUTPUT,END_OUTPUT_STATUS\[[0-9a-f]+\].* osc133=0,0,2,5,7' \
	'L 6 \(6\) flags=START_OUTPUT,END_OUTPUT,END_OUTPUT_STATUS\[[0-9a-f]+\].* osc133=0,0,1,4,255' \
	'L 7 \(7\) flags=START_OUTPUT,END_OUTPUT,END_OUTPUT_STATUS\[[0-9a-f]+\].* osc133=0,0,2,5,255' \
	'L 8 \(8\) flags=START_OUTPUT,END_OUTPUT\[[0-9a-f]+\].* osc133=0,0,3,5,0'

# Prompt properties may repeat or appear in any order; values must end.
start_pane osc133-properties 20 6 \
	'\033]133;A;foo=bar;k=s;id=1\007secondary\n\033]133;P;k=x;foo=bar;k=c\007continuation\n\033]133;A;k=second\007primary\n\033]133;P;k=continued\007primary\n'
check_raw_matches osc133-properties \
	'L 0 \(0\) flags=SECOND_PROMPT\[[0-9a-f]+\].* osc133=0,0,0,0,0' \
	'L 1 \(1\) flags=SECOND_PROMPT\[[0-9a-f]+\].* osc133=0,0,0,0,0' \
	'L 2 \(2\) flags=START_PROMPT\[[0-9a-f]+\].* osc133=0,0,0,0,0' \
	'L 3 \(3\) flags=START_PROMPT\[[0-9a-f]+\].* osc133=0,0,0,0,0'

$TMUX kill-server 2>/dev/null
exit $exit_status
