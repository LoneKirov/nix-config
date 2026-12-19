# Host directories match nixosConfigurations, and listing them is instant where
# a nix eval isn't.
function __kanto_hosts
    set -l given (commandline -xpc)
    for host in (path basename $DEVENV_ROOT/hosts/*/)
        contains -- $host $given; or echo $host
    end
end

# what follows -- goes to `nh os <command>`, so nh's completion knows it
function __kanto_nh_options
    set -l tokens (commandline -xpc)
    set -l dashes (contains -i -- -- $tokens)
    set -l after
    if test $dashes -lt (count $tokens)
        set after $tokens[(math $dashes + 1)..-1]
    end
    complete -C "nh os $tokens[2] $after "(commandline -ct)
end

complete -c kanto -f
complete -c kanto -n __fish_use_subcommand -a build -d "Build systems and diff against what each runs"
complete -c kanto -n __fish_use_subcommand -a push -d "Push systems to the kanto cache"
complete -c kanto -n __fish_use_subcommand -a test -d "Push, then activate without a boot entry"
complete -c kanto -n __fish_use_subcommand -a switch -d "Push, then activate and make the boot default"
complete -c kanto -n __fish_use_subcommand -a boot -d "Push, then make the boot default"
complete -c kanto -n __fish_use_subcommand -a upgrade -d "Run nixos-upgrade, returning to main's system"
complete -c kanto -n '__fish_seen_subcommand_from build push test switch boot upgrade; and not contains -- -- (commandline -xpc)' \
    -a '(__kanto_hosts)'
complete -c kanto -n '__fish_seen_subcommand_from test switch boot; and contains -- -- (commandline -xpc)' \
    -a '(__kanto_nh_options)'
