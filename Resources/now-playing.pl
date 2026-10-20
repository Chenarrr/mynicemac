#!/usr/bin/perl
#
# Loads the Now Playing adapter library into perl and prints one JSON line.
# perl is a platform binary, so MediaRemote answers it where it no longer
# answers the app (macOS 15.4+). See Sources/NowPlayingAdapter.
use strict;
use warnings;
use DynaLoader;

$| = 1;
my ($library, $action) = @ARGV;
die "usage: now-playing.pl <adapter library> [seek]\n" unless defined $library && -f $library;
# "seek" jumps to the time in NEX_SEEK; anything else reads Now Playing.
my $entry = (defined $action && $action eq "seek") ? "nex_now_playing_seek" : "nex_now_playing_get";
my $handle = DynaLoader::dl_load_file($library, 0)
    or die "now-playing: cannot load adapter: " . DynaLoader::dl_error() . "\n";
my $symbol = DynaLoader::dl_find_symbol($handle, $entry)
    or die "now-playing: adapter entry point missing: " . DynaLoader::dl_error() . "\n";
my $call = DynaLoader::dl_install_xsub("main::$entry", $symbol);
&$call();
