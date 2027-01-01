#!/usr/bin/perl
# PreToolUse hook for Bash. Stops careless commands, not a determined attacker.
# Blocks a command if the agent has a safe alternative, asks if only the user can decide.
# The agent reads the reason of a block. Only the user sees the reason of an ask.
# No output means no decision: the permission mode decides.

use strict;
use warnings;
use re '/a';
use Cwd ();
use JSON::PP ();

my $home = $ENV{HOME} // '';

# --- Decisions ---

my (@asks, @outside);

sub decide {
  my ($decision, $reason) = @_;
  print JSON::PP->new->encode({hookSpecificOutput => {
    hookEventName            => 'PreToolUse',
    permissionDecision       => $decision,
    permissionDecisionReason => $reason,
  }}), "\n";
  exit 0;
}

sub deny {
  my ($what, $instead) = @_;
  decide('deny', "Blocked: $what.\nInstead: $instead.");
}

sub deny_secret {
  my ($what, $instead) = @_;
  deny($what, "$instead. If that is not enough, ask the user");
}

sub ask {
  my ($what, $safer) = @_;
  my $reason = defined $safer ? "$what\nSafer: $safer" : $what;
  push @asks, $reason unless grep { $_ eq $reason } @asks;
}

# --- Parser ---
# Splits shell code into simple commands, the way the shell does.
# - Commands in `$(...)`, backticks, `<(...)`, `bash -c '...'`, `eval`, and a heredoc for a shell are
#   separate commands. A substitution leaves `$()` in the outer command.
# - Quotes, comments, output redirections, and the text of other heredocs are gone.
# - What comes before a command is gone: keywords, assignments, the path of the binary, and wrappers
#   such as `sudo`, `env`, and `timeout`. `xargs <command>` is there both with and without `xargs`.

# Each has `words`, and `reader`: the command that reads its output through a pipe.
# Three other kinds have no reader: `(` and `)` for a subshell, and `< <file>` for an input redirection.
my @commands;
my @heredocs;    # start at the next newline

my $shell = qr/^(?:ba|z|fi|da|k)?sh$/;
my $keyword = qr/^(?:if|elif|while|until|then|else|do|!|\{|\}|time|builtin|command|exec|nohup|noglob|nocorrect)$/;
my %wrapper_values = (    # the options that take a separate value
  sudo       => qr/^(?:-[ughpCDRT]|--user|--group)$/,
  env        => qr/^-[uCSP]$/,
  nice       => qr/^-n$/,
  timeout    => qr/^(?:-[sk]|--signal|--kill-after)$/,
  xargs      => qr/^-[InPLdsERJSa]$/,
  stdbuf     => qr/^-[ioe]$/,
  caffeinate => qr/^-[tw]$/,
);

sub add {
  my $command = {words => [@_]};
  push @commands, $command;
  return $command;
}

sub base_name {
  my $name = shift;
  $name =~ s{.*/}{}s unless $name =~ /^\$/;
  return $name;
}

# Code in a string. A heredoc of the outer command starts after the string, not in it.
sub parse_scope {
  my $code = shift;
  my @outer_heredocs = splice @heredocs;
  parse_subshell(\$code, '');
  @heredocs = @outer_heredocs;
}

sub parse_subshell {
  my ($s, $end) = @_;
  add('(');
  parse_list($s, $end);
  add(')');
}

# Adds the command without what comes before it. Returns nothing if there is no command.
sub add_command {
  my @words = @_;
  my ($is_env, $is_xargs);
  while (@words) {
    my $name = base_name($words[0]);
    if ($name =~ $keyword || $words[0] =~ /^[A-Za-z_]\w*\+?=/) {
      shift @words;
      shift @words if $name =~ /^(?:time|command)$/ && @words && $words[0] eq '-p';
    } elsif ($name eq 'function') {
      splice @words, 0, 2;
    } elsif ($name eq 'eval') {
      shift @words;
      parse_scope(join ' ', @words);
      return undef;
    } elsif (my $values = $wrapper_values{$name}) {
      shift @words;
      while (@words && $words[0] =~ /^-/) {
        my $option = shift @words;
        shift @words if $option =~ $values;
      }
      shift @words if $name eq 'timeout';
      $is_env = 1 if $name eq 'env';
      $is_xargs = 1 if $name eq 'xargs';
    } else {
      last;
    }
  }
  @words = ('env') if !@words && $is_env;
  return undef unless @words;
  $words[0] = base_name($words[0]);
  add('xargs', @words) if $is_xargs;
  if ($words[0] =~ $shell) {
    my ($option) = grep { $words[$_] =~ /^-[a-z]*c[a-z]*$/ } 1 .. $#words - 1;
    parse_scope($words[$option + 1]) if defined $option;
  }
  return add(@words);
}

# Reads `$(...)`, backticks, `${...}`, or `$((...))`. Returns nothing if there is none.
sub parse_expansion {
  my $s = shift;
  if ($$s =~ /\G\$\(\(((?:[^()]|\((?:[^()]|\([^()]*\))*\))*)\)\)/gc) {
    my $sum = $1;
    parse_text(\$sum, '');
    return '$()';
  }
  if ($$s =~ /\G\$\(/gc) {
    parse_subshell($s, ')');
    return '$()';
  }
  if ($$s =~ /\G`((?:[^`\\]+|\\.)*)`?/gcs) {
    my $code = $1;
    $code =~ s/\\([`\\\$])/$1/g;
    parse_scope($code);
    return '$()';
  }
  if ($$s =~ /\G\$\{((?:[^{}]|\{[^{}]*\})*)\}/gc) {
    my $parameter = $1;
    parse_text(\$parameter, '');
    return "\${$parameter}";
  }
  return undef;
}

# Reads the text of a double-quoted string, or of a heredoc if $end is empty, and the commands in it.
sub parse_text {
  my ($s, $end) = @_;
  my $text = '';
  while ((pos($$s) // 0) < length $$s) {
    last if $end && $$s =~ /\G"/gc;
    next if $$s =~ /\G\\\n/gc;
    if ($$s =~ /\G\\([\$`"\\])/gc) { $text .= $1 }
    elsif (defined(my $value = parse_expansion($s))) { $text .= $value }
    elsif ($$s =~ /\G([^"\\\$`]+|.)/gcs) { $text .= $1 }
  }
  return $text;
}

sub parse_heredocs {
  my $s = shift;
  for my $heredoc (splice @heredocs) {
    my $body = '';
    while ((pos($$s) // 0) < length $$s && $$s =~ /\G([^\n]*)\n?/gc) {
      my $line = $1;
      $line =~ s/^\t+// if $heredoc->{dash};
      last if $line eq $heredoc->{end};
      $body .= "$line\n";
    }
    if ($heredoc->{shell}) { parse_scope($body) }
    elsif (!$heredoc->{quoted}) { parse_text(\$body, '') }
  }
}

# Reads commands up to $end, which is `)`, or empty for the end of the code.
# The words of an array are not a command, but there can be commands in them.
sub parse_list {
  my ($s, $end, $is_array) = @_;
  my (@words, $word, $redirect, $quoted, $producer, @own_heredocs);
  my $is_pattern = 0;    # before the `)` of a pattern in `case`

  my $end_word = sub {
    return unless defined $word;
    my $done = $word;
    undef $word;
    if (defined $redirect) {
      if ($redirect =~ /^<<-?$/) {
        my $heredoc = {end => $done, dash => $redirect eq '<<-', quoted => $quoted};
        push @heredocs, $heredoc;
        push @own_heredocs, $heredoc;
      } elsif ($redirect eq '<') {
        add('<', $done);
      }
      undef $redirect;
    } elsif ($done ne '') {
      push @words, $done;
      if ($done eq 'in' && @words > 2 && $words[-3] eq 'case'
        && !grep { $_ !~ $keyword } @words[0 .. $#words - 3]) {
        $is_pattern = 1;
        @words = ();
      } elsif ($done eq 'esac' && @words == 1) {
        $is_pattern = 0;
        @words = ();
      }
    }
    undef $quoted;
  };
  my $end_command = sub {
    my $is_piped = shift;
    $end_word->();
    undef $redirect;
    my $command = $is_array ? undef : add_command(@words);
    $producer->{reader} = $command if $producer;
    if ($command && $command->{words}[0] =~ $shell) { $_->{shell} = 1 for @own_heredocs }
    $producer = $is_piped ? $command : undef;
    @words = @own_heredocs = ();
  };
  my $append = sub {
    $word = ($word // '') . shift;
  };

  while ((pos($$s) // 0) < length $$s) {
    if ($$s =~ /\G\\\n/gc) { }
    elsif ($$s =~ /\G[ \t\r]+/gc) { $end_word->() }
    elsif (!defined $word && $$s =~ /\G#[^\n]*/gc) { }
    elsif ($$s =~ /\G\n/gc) {
      # After `|`, the command continues on the next line.
      $end_word->();
      $end_command->(0) if @words || !$producer;
      parse_heredocs($s);
    }
    # In arithmetic, `<<` does not start a heredoc.
    elsif (!defined $word && $$s =~ /\G\(\([^()\n]*<<[^()\n]*\)\)/gc) { }
    elsif ($$s =~ /\G[<>]\(/gc) {
      parse_subshell($s, ')');
      $append->('$()');
    }
    elsif ($$s =~ /\G(<<<|<<-|<<|<>|>>|>\||>&|<&|&>>|&>|<|>)/gc) {
      my $kind = $1;
      undef $word if defined $word && $word =~ /^\d+$/;
      $end_word->();
      $redirect = $kind;
    }
    elsif ($is_pattern && $$s =~ /\G\|/gc) {
      $end_word->();
      if ($is_pattern) { @words = () } else { $end_command->(1) }
    }
    elsif ($$s =~ /\G;(?:;&?|&|\|)/gc) { $end_command->(0); $is_pattern = 1 }
    elsif ($$s =~ /\G\|(?!\|)&?/gc) { $end_command->(1) }
    elsif ($$s =~ /\G(?:;|&|\|\|)/gc) { $end_command->(0) }
    elsif ($$s =~ /\G\)/gc) {
      $end_word->();
      if ($is_pattern) { $is_pattern = 0; @words = (); next }
      $end_command->(0);
      return if $end;
    }
    elsif ($$s =~ /\G\(\s*\)/gc) { undef $word; @words = () }    # a function
    elsif (defined $word && $word =~ /=$/ && $$s =~ /\G\(/gc) { parse_list($s, ')', 1) }
    elsif (defined $word && $$s =~ /\G(\([^()]*\))/gc) { $append->($1) }
    elsif ($$s =~ /\G\(/gc) { parse_subshell($s, ')') unless $is_pattern }
    elsif ($$s =~ /\G'([^']*)'?/gc) { $append->($1); $quoted = 1 }
    elsif ($$s =~ /\G\$'((?:[^'\\]+|\\.)*)'?/gcs) { $append->($1); $quoted = 1 }
    elsif ($$s =~ /\G\$?"/gc) { $append->(parse_text($s, '"')); $quoted = 1 }
    elsif ($$s =~ /\G\\(.)/gcs) { $append->($1); $quoted = 1 }
    elsif (defined(my $value = parse_expansion($s))) { $append->($value) }
    elsif ($$s =~ /\G([^\s\\'"\$`()<>;&|]+|.)/gcs) { $append->($1) }
  }
  $end_command->(0);
}

# --- Matching ---

my (@words, @args, $text, $reader);    # the current command

sub as_text {
  my $line = join ' ', @_;
  $line =~ s/\s/ /g;
  return $line;
}

# `is('git push')` skips the options before a subcommand, e.g. `git -C <dir> push`.
# After a match, @args has the words after the last subcommand.
sub is {
  my ($name, @subcommands) = split ' ', shift;
  return 0 unless $words[0] =~ /^(?:$name)$/;
  my @rest = @words[1 .. $#words];
  for my $subcommand (@subcommands) {
    while (@rest && $rest[0] =~ /^-/) {
      my $option = shift @rest;
      shift @rest if $option =~ /^(?:-[CcRSD]|--(?:repo|git-dir|work-tree|dir|source|destination|config))$/;
    }
    return 0 unless @rest && $rest[0] =~ /^(?:$subcommand)$/;
    shift @rest;
  }
  @args = @rest;
  return 1;
}

sub has {
  for my $option (@_) {
    return 1 if grep { ref $option ? $_ =~ $option : $_ eq $option } @args;
  }
  return 0;
}

# --- Secrets ---
# These rules also match text inside a word, e.g. `ssh host "cat .env"`.

my $b = qr/[^\w-]/;
my $readers = qr/(?:^|$b)(?:cat|head|tail|less|more|bat|grep|rg|awk|sed|cut|sort|strings|xxd|od|base64|cp|scp|source)$b|^</;
my $secret_files = qr{\.config/glab-cli/config\.yml|\.config/gh/hosts\.yml|\.netrc|\.aws/credentials|\.git-credentials|\.docker/config\.json|\.npmrc};
my $secret_names = qr/token|secret|passw(?:or)?d|api_?key|credential/i;

sub check_secrets {
  if ($text =~ /(?:^|$b)(?:gh|glab)$b/ && $text =~ /${b}auth$b/ && $text =~ /${b}status(?:$b|$)/
    && $text =~ /$b(?:--show-token|-t)(?:$b|$)/) {
    deny('printing the auth token', '`auth status` without `-t` or `--show-token`');
  }
  if ($text =~ /(?:^|$b)gh$b/ && $text =~ /${b}auth$b+token(?:$b|$)/) {
    deny_secret('printing the GitHub token', '`gh auth status` to check the login, `gh api` to call the API');
  }
  if ($text =~ /(?:^|$b)glab$b/ && $text =~ /${b}config$b+get$b(?:.*$b)?token(?:$b|$)/) {
    deny_secret('printing the GitLab token', '`glab auth status` to check the login, `glab api` to call the API');
  }
  if ($text =~ /(?:^|$b)git$b/ && $text =~ /${b}credential$b+fill(?:$b|$)/) {
    deny_secret('printing a git credential', '`git ls-remote origin` to test the access');
  }

  if ($text =~ $readers) {
    # `-i <key>` uses the key without printing it.
    (my $without_identity = $text) =~ s{ -i ?[^ ]*\.ssh/id_[^ ]*}{}g;
    if ($without_identity =~ m{\.ssh/id_[\w*-]+(?:[^\w.*-]|$)}) {
      deny_secret('reading an SSH private key', 'the `.pub` file, or `ssh-add -l`');
    }
    if ($text =~ m{(?:~|\$HOME|\$\{HOME\}|\Q$home\E)/(?:$secret_files)(?:[^\w.-]|$)}) {
      deny_secret('reading a credential file in the home directory',
        '`gh auth status` or `glab auth status` to check a login');
    }
    # Templates have no secrets. The last word of `cp` is the target, not a read.
    (my $sources = $text) =~ s/\.env\.(?:example|sample)//g;
    $sources =~ s/^(cp .*) [^ ]+$/$1/;
    if ($sources =~ m{(?:^|[\s/'"])\.env(?:\.[^\s/'"]+)?(?:[\s'"]|$)}) {
      deny_secret('reading a `.env` file', '`.env.example`');
    }
  }

  # `env | cut -d= -f1` prints only the names.
  if ($text =~ /^(?:env|printenv|export(?: -p)?|set|(?:declare|typeset) -[A-Za-z]*[px])$/ && $reader !~ /^cut -d ?= -f ?1$/) {
    deny_secret('printing all environment variables',
      '`printenv NAME` for one value, `env | cut -d= -f1` for the names');
  }
  # A login command reads the secret from the pipe and does not print it.
  if ($reader !~ /^(?:.* --(?:password-stdin|with-token)|gh secret set)(?: |$)/) {
    # `${NAME:+set}` does not print the value.
    (my $values = $text) =~ s/\$\{\w+:?\+[^}]*\}//g;
    if ($values =~ /(?:^|$b)(?:echo|printf|printenv|declare|typeset)$b/
      && $values =~ /(?:\$\{?|printenv\s+|-p\s+)\w*$secret_names/) {
      deny_secret('printing a secret environment variable',
        '`[ -n "$NAME" ] && echo set` to check that it is set');
    }
  }

  # gpg accepts shortened long options, e.g. `--export-secret-k`.
  if ($text =~ /(?:^|$b)gpg2?$b/ && $text =~ /$b--export-secret/) {
    deny_secret('exporting a GPG secret key', '`gpg --list-secret-keys`');
  }
  if ($text =~ m{\.gnupg/private-keys-v1\.d}) {
    deny_secret('reading GPG private key files', '`gpg --list-secret-keys`');
  }
  if ($text =~ /(?:^|$b)security$b/) {
    if ($text =~ /${b}find-(?:generic|internet)-password(?:$b|$)/ && $text =~ /$b-[A-Za-z]*[wg]/) {
      deny('printing a Keychain secret', 'the same command without `-w` and `-g`');
    }
    if ($text =~ /${b}dump-keychain(?:$b|$)/ && $text =~ /$b-[A-Za-z]*d/) {
      deny('printing all Keychain secrets', 'the same command without `-d`');
    }
  }
}

# --- Downloads ---

# Takes the code of the whole call, because the parser does not keep what is in a substitution.
sub check_download_substitution {
  (my $code = shift) =~ s/\\\n/ /g;
  if ($code =~ m{(?:(?:ba|z|fi)?sh(?:\h+-[A-Za-z]*c)?|eval|source|(?:^|[\s;&|])\.)\h+(?:<\h+)?["']?[\$<]\(\h*(?:curl|wget)\h}m) {
    deny_download();
  }
}

sub check_download_pipe {
  my $next = shift;
  return unless is('curl|wget');
  while ($next = $next->{reader}) {
    my ($name, @options) = @{$next->{words}};
    # With `-c`, the shell runs its argument, not its input.
    deny_download() if $name =~ $shell && !grep { /^-[a-z]*c$/ } @options;
  }
}

sub deny_download {
  deny('running a remote download in a shell', 'download it to a file, read it, then run it');
}

# --- Git, forges, chezmoi ---

my $spice = 'git-spice branch|b|stack|s|upstack|us|downstack|ds';

sub check_blocks {
  # `git restore --staged` without `--worktree` only unstages.
  if (is('git checkout|switch') && has('.', './', '--', qr/^-[A-Za-z]*f$/, '--force', '--discard-changes')
    || is('git reset') && has('--hard')
    || is('git restore') && (!has('--staged', '-S') || has('--worktree', '-W'))) {
    deny('discarding uncommitted changes',
      'commit them or use `git stash push`, or ask the user to run the command');
  }
  if (is('git push') && has('--force', qr/^-[A-Za-z]*f[A-Za-z]*$/, qr/^\+./)) {
    deny('force push', '`--force-with-lease` on your own branch, or ask the user');
  }
  if (is("$spice submit|s") && has('--force')) {
    deny('force push without safety checks', 'the same command without `--force`, or ask the user');
  }
  if (is('git clean') && has('--force', qr/^-[A-Za-z]*f/) && !has('--dry-run', qr/^-[A-Za-z]*n/)) {
    deny('`git clean` with `-f`', '`git clean -n` to list the files, then `rm` with the paths');
  }
  if (is('xargs rm') || is('xargs sh|bash|zsh') && has(qr/(?:^|[^\w-])rm\s/)) {
    deny('rm through xargs, because the hook cannot see the targets', '`rm` with the paths');
  }
  if ($text =~ m{^fd (?:.* )?(?:-[xX]|--exec(?:-batch)?) (?:[^ ]*/)?rm(?: |$)}) {
    deny('rm through fd, because the hook cannot see the targets', '`find -delete`, or `rm` with the paths');
  }
}

sub check_asks {
  return if grep { /^(?:--help|-h)$/ } @words;

  if (is('git branch') && (has(qr/^-[A-Za-z]*D[A-Za-z]*$/) || has('--delete', qr/^-[A-Za-z]*d/) && has('--force', qr/^-[A-Za-z]*f/))) {
    ask('Deletes a branch even if it is not merged.', '`git branch -d`');
  }
  if (is('git-spice branch|b delete|d|rm') && has('--force')) {
    ask('Deletes branches even if they are not merged.', 'the same command without `--force`');
  }
  if (is('git-spice stack|s|upstack|us delete|d') && has('--force')) {
    ask('Deletes several branches of a stack, even if they are not merged.',
      '`git-spice branch delete` for each branch');
  }
  ask('Merges branches into trunk with git-spice.') if is("$spice merge|m");
  ask('Permanently deletes stashed changes.') if is('git stash drop|clear');
  if (is('git push')) {
    ask('Deletes a branch or a tag on the remote.') if has('--delete', '-d', qr/^:./);
    if (has(qr/^--force-with-lease(?:=|$)/) && has(qr{^(?:.*:)?(?:refs/heads/)?(?:main|master)$})) {
      ask('Force-pushes the main branch.', 'a new commit and a normal push');
    }
  }
  if (is('git worktree remove') && has('-f', '-ff', '--force')) {
    my ($path) = grep { !/^-/ } @args;
    # A path with a variable gets no decision, as for rm.
    if (defined $path && $path !~ /[\$`]/ && !is_temp_path($path)) {
      ask("Deletes a worktree and its uncommitted changes:\n  - $path", 'the same command without `--force`');
    }
  }

  ask('Permanently deletes a GitHub repo.', '`gh repo archive`') if is('gh repo delete');
  ask('Merges a GitHub PR.') if is('gh pr merge');
  ask('Permanently deletes a GitLab project.', '`glab repo update --archive`') if is('glab repo|project delete');
  ask('Merges a GitLab MR.') if is('glab mr merge|accept');
  ask('Permanently deletes a GitLab MR.', '`glab mr close`') if is('glab mr delete|del');

  ask('Permanently deletes dotfiles and their chezmoi source.', '`chezmoi forget`') if is('chezmoi destroy');
  ask('Permanently deletes the chezmoi source directory, config, and state.') if is('chezmoi purge');
}

# --- rm and find ---
# Allowed: targets inside the session start directory, the temp directories, and `~/.ai`.

my $project;       # undefined if not known
my @temp_roots;
my @roots;
my $base;          # of relative paths, undefined if not known
my @outer_bases;

sub resolve_dir {
  my $dir = shift;
  $dir = '/' if $dir eq '';
  return -d $dir ? Cwd::realpath($dir) : undef;
}

sub split_path {
  return $_[0] =~ m{^(.*)/([^/]*)$}s;
}

sub is_inside {
  my ($path, @dirs) = @_;
  return scalar grep { index($path, "$_/") == 0 } @dirs;
}

sub is_temp_path {
  my $path = shift;
  return 0 if $path !~ m{^/} || $path =~ /\.\./;
  my ($parent, $name) = split_path($path);
  my $dir = resolve_dir($parent);
  return defined $dir && is_inside("$dir/$name", @temp_roots);
}

# Returns `ok`, `outside`, or why the target cannot be resolved.
sub target_status {
  my ($target, $is_project_ok) = @_;
  $target =~ s{^~(?=/|$)}{$home};
  return 'variable' if $target =~ /[\$`]|^~/;
  if ($target !~ m{^/}) {
    return 'cd' unless defined $base;
    $target = "$base/$target";
  }

  my $path;
  if ($target =~ /^([^*?\[]*)[*?\[]/) {
    my ($parent, $name) = split_path($1);
    $path = resolve_dir($parent);
    return 'missing' unless defined $path;
    return 'outside' if $target =~ m{[*?\[].*/\.\.(?:/|$)}s;
    # `/tmp/foo-*` is fine, `/tmp/*` is not.
    return 'ok' if $name ne '' && is_inside("$path/$name", @temp_roots);
    $is_project_ok = 1;
  } else {
    # A trailing slash makes rm follow a symlink.
    my $is_followed = $target =~ m{/$} && -d $target;
    $target =~ s{(?<=.)/+$}{} unless $is_followed;
    my ($parent, $name) = split_path($target);
    if ($is_followed || $name =~ /^\.{0,2}$/) {
      $path = resolve_dir($target);
    } else {
      # Resolve only the parent: `rm` removes a symlink, not its target.
      my $dir = resolve_dir($parent);
      $path = "$dir/$name" if defined $dir;
    }
    return 'missing' unless defined $path;
  }

  return 'ok' if is_inside($path, @roots);
  return 'no project' unless defined $project;
  return $is_project_ok && $path eq $project ? 'ok' : 'outside';
}

# A target that cannot be resolved gets no decision.
sub check_rm {
  my $is_option_ok = 1;
  for my $word (@args) {
    if ($is_option_ok && $word eq '--') { $is_option_ok = 0; next }
    next if $is_option_ok && $word =~ /^-/;
    push @outside, $word if target_status($word) eq 'outside';
  }
}

# A target that cannot be resolved gets a block, because the `Bash(find *)` allow rule skips the
# permission mode.
sub check_find {
  my @rest = @args;
  my @paths;
  # The start paths come before the first expression. macOS `-f` takes a path.
  while (@rest) {
    my $word = shift @rest;
    if ($word eq '-f') { push @paths, shift @rest if @rest; next }
    next if !@paths && $word =~ /^-[HLPEXdsx]+$/;
    last if $word =~ /^-|^[(!]$/;
    push @paths, $word;
  }
  @paths = ('.') unless @paths;
  for my $path (@paths) {
    # find deletes only the entries below a start path, so the project itself is fine.
    my $status = target_status($path, 1);
    my $what = "find -delete on `$path`";
    if ($status eq 'outside') { push @outside, $path }
    elsif ($status eq 'variable') { deny($what, 'a path without variables or command substitution') }
    elsif ($status eq 'cd') { deny("$what, because the hook cannot resolve the `cd` before it", 'an absolute path') }
    elsif ($status eq 'missing') { deny("$what, because the parent directory does not exist", 'an existing path') }
    elsif ($status eq 'no project') {
      deny("$what, because the session start directory is not known", 'ask the user to run the command');
    }
  }
}

sub change_base {
  shift @args while @args && $args[0] =~ /^-(?:-|[LPqs]+)$/;
  my $target = @args ? $args[0] : $home;
  if ($words[0] eq 'popd' || $target =~ /^-/) { undef $base; return }
  $target =~ s{^~(?=/|$)}{$home};
  $target = "$base/$target" if $target !~ m{^/} && defined $base;
  $base = $target =~ m{^/} && $target !~ /[\$`~*?\[\{]/ ? resolve_dir($target) : undef;
}

my $find_delete = qr{ (?:-delete|-exec(?:dir)? (?:sudo )?(?:[^ ]*/)?(?:rm|(?:ba|z)?sh -c (?:.*[^\w-])?rm))(?: |$)};

sub check_paths {
  # After a subshell, the directory is the same as before.
  if ($words[0] eq '(') { push @outer_bases, $base }
  elsif ($words[0] eq ')') { $base = pop @outer_bases }
  elsif (is('cd|pushd|popd')) { change_base() }
  elsif (is('rm')) { check_rm() }
  elsif (is('find') && $text =~ $find_delete) { check_find() }
}

# --- Main ---

sub check_command {
  my ($code, $cwd) = @_;

  $project = resolve_dir($ENV{CLAUDE_PROJECT_DIR}) if ($ENV{CLAUDE_PROJECT_DIR} // '') ne '';
  @temp_roots = grep { defined } map { resolve_dir($_) } grep { ($_ // '') ne '' } '/tmp', $ENV{TMPDIR};
  @roots = grep { defined } $project, @temp_roots, resolve_dir("$home/.ai");
  $base = $cwd // Cwd::getcwd();

  check_download_substitution($code);
  parse_list(\$code, '');
  for my $command (@commands) {
    @words = @{$command->{words}};
    $text = as_text(@words);
    $reader = $command->{reader} ? as_text(@{$command->{reader}{words}}) : '';
    check_download_pipe($command);
    check_secrets();
    check_blocks();
    check_asks();
    check_paths();
  }

  if (@outside) {
    unshift @asks, join("\n  - ", 'Deletes files outside the project:', @outside) . "\nSafer: `trash <path>`";
  }
  decide('ask', join "\n", @asks) if @asks;
}

my $input = do { local $/; <STDIN> } // '';
exit 0 if $input !~ /\S/;
# If the hook fails, Claude Code runs the command. So ask instead.
eval {
  my $call = JSON::PP->new->utf8->decode($input);
  my ($code, $cwd) = ($call->{tool_input}{command} // '', $call->{cwd});
  utf8::encode($_) for grep { defined } $code, $cwd;    # paths are bytes
  check_command($code, $cwd);
  1;
} or decide('ask', "The guard hook failed, so it did not check this command:\n$@");
