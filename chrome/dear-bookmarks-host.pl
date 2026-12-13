#!/usr/bin/perl
# Chrome native-messaging proxy. Chrome speaks length-prefixed JSON on stdin
# and stdout. Dear speaks one JSON object per line on a local socket.
use strict;
use warnings;
use IO::Select;
use IO::Socket::UNIX;

my $path = "$ENV{HOME}/Library/Application Support/Dear/bookmarks.sock";
my $socket;
for (1 .. 25) {
    $socket = IO::Socket::UNIX->new(Type => SOCK_STREAM(), Peer => $path);
    last if $socket;
    select(undef, undef, undef, 0.2);
}
exit 1 unless $socket;
$socket->autoflush(1);
binmode STDIN;
binmode STDOUT;
STDOUT->autoflush(1);

sub read_chrome {
    my $header;
    my $got = read(STDIN, $header, 4);
    return undef unless defined $got && $got == 4;
    my $length = unpack('V', $header);
    return undef if !defined $length || $length < 2 || $length > 1_000_000;
    my $body = '';
    while (length($body) < $length) {
        my $chunk;
        my $read = read(STDIN, $chunk, $length - length($body));
        return undef unless defined $read && $read > 0;
        $body .= $chunk;
    }
    return $body;
}

sub write_chrome {
    my ($json) = @_;
    print STDOUT pack('V', length($json)), $json;
}

my $select = IO::Select->new(\*STDIN, $socket);
my $pending = '';
while (1) {
    my @ready = $select->can_read();
    last unless @ready;
    for my $handle (@ready) {
        if ($handle == \*STDIN) {
            my $json = read_chrome();
            exit 0 unless defined $json;
            print $socket $json, "\n";
        } else {
            my $read = sysread($socket, my $chunk, 65536);
            exit 0 unless defined $read && $read > 0;
            $pending .= $chunk;
            while ($pending =~ s/^(.*?)\n//s) {
                my $line = $1;
                next if $line eq '';
                write_chrome($line);
            }
        }
    }
}
