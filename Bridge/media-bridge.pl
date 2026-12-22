#!/usr/bin/perl
# Hosts libUltiMedia.dylib inside Apple's perl. Usage: media-bridge.pl /path/to/libUltiMedia.dylib
use strict;
use warnings;
use DynaLoader;

my $path = shift @ARGV or die "missing library path\n";
my $library = DynaLoader::dl_load_file($path, 0) or die DynaLoader::dl_error() . "\n";
my $symbol = DynaLoader::dl_find_symbol($library, "ulti_media_run") or die "missing symbol\n";
DynaLoader::dl_install_xsub("main::ulti_media_run", $symbol);
main::ulti_media_run();
