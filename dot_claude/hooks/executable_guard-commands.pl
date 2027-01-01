#!/usr/bin/perl
# Splits shell code on stdin into simple commands, one per line:
#   <command> TAB <command that reads its output through a pipe, or nothing>
# - Commands in `$(...)`, backticks, `<(...)`, `bash -c '...'`, `eval`, and a heredoc for a shell get
#   their own lines. A substitution leaves `$()` in the outer command.
# - Quotes, comments, output redirections, and the text of other heredocs are gone.
#   An input redirection is the line `< <file>`.
# - What comes before a command is gone: keywords, assignments, a path to the binary, and wrappers
#   such as `sudo`, `env`, and `timeout`. `xargs <command>` is there both with and without `xargs`.
# - `(` and `)` lines mark a subshell.
# - A space or a newline inside a word is \x1f.

use strict;
use warnings;

my @lines;       # [command, consumer]
my @heredocs;    # heredocs that start at the next newline

my $shell = qr/^(?:ba|z|fi|da|k)?sh$/;
my %wrapper_values = (    # the options that take a separate value
  sudo    => qr/^-[ughpCDRT]$/,
  env     => qr/^-[uCSP]$/,
  nice    => qr/^-n$/,
  timeout => qr/^-[sk]$/,
  xargs   => qr/^-[InPLdsERJSa]$/,
);

sub encode { my $s = shift; $s =~ s/\s/\x1f/g; $s }
sub decode { my $s = shift; $s =~ tr/\x1f/ /; $s }

sub parse_scope {
  my $code = shift;
  push @lines, ['(', ''];
  parse_list(\$code, '');
  push @lines, [')', ''];
}

# Returns the index of the command's own line, or -1.
sub emit {
  my @words = @_;
  my $env;
  while (@words) {
    my $name = $words[0];
    $name =~ s{.*/}{} unless $name =~ /^\$/;
    if ($name =~ /^(?:if|elif|while|until|then|else|do|!|\{|\}|time|builtin|command|exec|nohup)$/
      || $name =~ /^[A-Za-z_]\w*\+?=/) {
      shift @words;
    } elsif ($name eq 'function') {
      splice @words, 0, 2;
    } elsif ($name eq 'eval') {
      shift @words;
      parse_scope(decode(join ' ', @words));
      return -1;
    } elsif (my $values = $wrapper_values{$name}) {
      shift @words;
      while (@words && $words[0] =~ /^-/) {
        my $option = shift @words;
        shift @words if $option =~ $values;
      }
      shift @words if $name eq 'timeout';
      $env = 1 if $name eq 'env';
      push @lines, [join(' ', 'xargs', command_words(@words)), ''] if $name eq 'xargs';
    } else {
      last;
    }
  }
  @words = ('env') if !@words && $env;
  return -1 unless @words;
  @words = command_words(@words);
  if ($words[0] =~ $shell) {
    for my $i (1 .. $#words - 1) {
      next unless $words[$i] =~ /^-[a-z]*c[a-z]*$/;
      parse_scope(decode($words[$i + 1]));
      last;
    }
  }
  push @lines, [join(' ', @words), ''];
  return $#lines;
}

sub command_words {
  my ($name, @rest) = @_;
  return () unless defined $name;
  $name =~ s{.*/}{} unless $name =~ /^\$/;
  return ($name, @rest);
}

# Reads the text of a double-quoted string or a heredoc, and the commands in it.
sub parse_text {
  my ($s, $end) = @_;
  my $text = '';
  while (pos($$s) // 0 < length $$s) {
    last if (pos($$s) // 0) >= length $$s;
    if ($end && $$s =~ /\G"/gc) { last }
    elsif ($$s =~ /\G\\\n/gc) { }
    elsif ($$s =~ /\G\\([\$`"\\])/gc) { $text .= $1 }
    elsif (defined(my $value = parse_expansion($s))) { $text .= $value }
    elsif ($$s =~ /\G([^"\\\$`]+|.)/gcs) { $text .= $1 }
  }
  return encode($text);
}

# Reads `$(...)`, backticks, `${...}`, or `$((...))`. Returns nothing if there is none.
sub parse_expansion {
  my $s = shift;
  if ($$s =~ /\G\$(\(\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)\))/gc) { return '$()' }
  if ($$s =~ /\G\$\(/gc) {
    push @lines, ['(', ''];
    parse_list($s, ')');
    push @lines, [')', ''];
    return '$()';
  }
  if ($$s =~ /\G`((?:[^`\\]|\\.)*)`?/gcs) {
    my $code = $1;
    $code =~ s/\\([`\\\$])/$1/g;
    parse_scope($code);
    return '$()';
  }
  if ($$s =~ /\G(\$\{(?:[^{}]|\{[^{}]*\})*\})/gc) { return encode($1) }
  return undef;
}

sub read_heredocs {
  my $s = shift;
  for my $heredoc (splice @heredocs) {
    my $body = '';
    while ($$s =~ /\G([^\n]*)(\n|\z)/gc) {
      my ($line, $newline) = ($1, $2);
      (my $mark = $line) =~ s/^\t+//;
      last if ($heredoc->{dash} ? $mark : $line) eq $heredoc->{end};
      $body .= "$line\n";
      last if $newline eq '';
    }
    if ($heredoc->{shell}) { parse_scope($body) }
    elsif (!$heredoc->{quoted}) { parse_text(\$body, 0) }
  }
}

# Reads commands up to $end, which is `)` or nothing for the end of the code.
sub parse_list {
  my ($s, $end) = @_;
  my (@words, $word, $redirect, $quoted);
  my $cases = 0;
  my $producer = -1;    # the command before the current `|`
  my @own_heredocs;

  my $end_word = sub {
    return unless defined $word;
    my $done = $word;
    undef $word;
    if (defined $redirect) {
      my $kind = $redirect;
      undef $redirect;
      if ($kind =~ /^<<-?$/) {
        my $heredoc = {end => decode($done), dash => $kind eq '<<-', quoted => $quoted};
        push @heredocs, $heredoc;
        push @own_heredocs, $heredoc;
      } elsif ($kind eq '<') {
        push @lines, ["< $done", ''];
      }
    } elsif ($done ne '') {
      push @words, $done;
      if ($done eq 'in' && grep { $_ eq 'case' } @words[0 .. ($#words > 1 ? $#words - 2 : 0)]) {
        $cases++;
        @words = ();
      } elsif ($done eq 'esac' && @words == 1) {
        $cases-- if $cases;
        @words = ();
      }
    }
    $quoted = 0;
  };
  my $end_command = sub {
    my $piped = shift;
    $end_word->();
    undef $redirect;
    my $index = @words ? emit(@words) : -1;
    my $command = $index < 0 ? '' : $lines[$index][0];
    $lines[$producer][1] = $command if $producer >= 0;
    if ($command =~ /^(\S+)/ && $1 =~ $shell) { $_->{shell} = 1 for @own_heredocs }
    $producer = $piped ? $index : -1;
    @words = @own_heredocs = ();
  };

  while ((pos($$s) // 0) < length $$s) {
    if ($$s =~ /\G\\\n/gc) { }
    elsif ($$s =~ /\G[ \t\r]+/gc) { $end_word->() }
    elsif (!defined $word && $$s =~ /\G#[^\n]*/gc) { }
    elsif ($$s =~ /\G\n/gc) {
      # After `|`, the command continues on the next line.
      $end_word->();
      $end_command->(0) if @words || $producer < 0;
      read_heredocs($s);
    }
    elsif ($$s =~ /\G[<>]\(/gc) {
      push @lines, ['(', ''];
      parse_list($s, ')');
      push @lines, [')', ''];
      $word = ($word // '') . '$()';
    }
    elsif ($$s =~ /\G(<<<|<<-|<<|<>|>>|>\||>&|<&|&>>|&>|<|>)/gc) {
      my $kind = $1;
      undef $word if defined $word && $word =~ /^\d+$/;
      $end_word->();
      $redirect = $kind;
    }
    elsif ($$s =~ /\G\|(?!\|)&?/gc) { $end_command->(1) }
    elsif ($$s =~ /\G(?:;|&|\|\|)/gc) { $end_command->(0) }
    elsif ($$s =~ /\G\)/gc) {
      if ($cases) { undef $word; @words = (); next }
      $end_command->(0);
      return if $end;
    }
    elsif (defined $word && $$s =~ /\G\(\s*\)/gc) { undef $word; @words = () }
    elsif (defined $word && $word =~ /=$/ && $$s =~ /\G\(/gc) {
      # An array. Its words are not a command.
      my $first = @lines;
      parse_list($s, ')');
      $#lines = $first - 1;
    }
    elsif (defined $word && $$s =~ /\G(\([^()]*\))/gc) { $word .= encode($1) }
    elsif ($$s =~ /\G\(/gc) {
      next if $cases && !@words;
      push @lines, ['(', ''];
      parse_list($s, ')');
      push @lines, [')', ''];
    }
    elsif ($$s =~ /\G'([^']*)'?/gc) { $word = ($word // '') . encode($1); $quoted = 1 }
    elsif ($$s =~ /\G\$'((?:[^'\\]|\\.)*)'?/gcs) { $word = ($word // '') . encode($1); $quoted = 1 }
    elsif ($$s =~ /\G\$?"/gc) { my $text = parse_text($s, 1); $word = ($word // '') . $text; $quoted = 1 }
    elsif ($$s =~ /\G\\(.)/gcs) { $word = ($word // '') . encode($1); $quoted = 1 }
    elsif (defined(my $value = parse_expansion($s))) { $word = ($word // '') . $value }
    elsif ($$s =~ /\G([^\s\\'"\$`()<>;&|]+|.)/gcs) { $word = ($word // '') . $1 }
  }
  $end_command->(0);
}

my $code = do { local $/; <STDIN> } // '';
parse_list(\$code, '');
print map { "$_->[0]\t$_->[1]\n" } @lines;
