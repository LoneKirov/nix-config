# usage: DEVENV_ROOT=<dir with hosts/alpha and hosts/beta> fish --no-config check.fish \
#   <directory holding kanto.fish> <directory holding nh.fish>
#
# fish only loads completions for commands on PATH, so kanto and nh have to be
# on it. Errors in completion code go straight to fish's stderr rather than
# through `complete -C`, so the caller has to fail on any stderr output too.
set -p fish_complete_path $argv

function expect --argument-names line
    set -l want $argv[2..]
    set -l got (complete -C $line | string replace -r '\t.*' '')
    if test "$got" != "$want"
        echo "completing '$line' gave [$got], not [$want]" >&2
        return 1
    end
end

function expect_match --argument-names line pattern
    set -l results (complete -C $line)
    if not string match -qr -- $pattern $results
        echo "completing '$line' gave nothing matching $pattern, only:" >&2
        printf '  %s\n' $results[1..10] >&2
        return 1
    end
end

set -l failed 0
expect 'kanto ' boot build push switch test upgrade; or set failed 1
expect 'kanto b' boot build; or set failed 1
expect 'kanto switch ' alpha beta; or set failed 1
# a host already given isn't offered again
expect 'kanto upgrade alpha ' beta; or set failed 1
# after --, nh's own completion for `nh os <command>`
expect_match 'kanto test alpha -- --use' '^--use-substitutes\t'; or set failed 1
expect_match 'kanto switch alpha -- --dry --sh' '^--show-trace\t'; or set failed 1
# build, push and upgrade take no nh options
expect 'kanto push alpha -- '; or set failed 1
expect 'kanto build alpha -- '; or set failed 1
exit $failed
