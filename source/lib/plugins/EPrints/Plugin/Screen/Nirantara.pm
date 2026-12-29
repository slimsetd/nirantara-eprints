# SPDX-License-Identifier: LGPL-3.0-only
# Copyright 2026 Difoss Development Team.
package EPrints::Plugin::Screen::Nirantara;
use strict;
use warnings;
use utf8;
use EPrints::Plugin::Screen;
use POSIX qw(strftime);
use Time::Local qw(timegm_modern);
use Fcntl qw(O_RDONLY O_RDWR O_NOFOLLOW O_NONBLOCK :mode :flock);
use JSON::PP;
use Digest::SHA qw(sha256_hex hmac_sha256_hex);
use File::Temp qw(tempfile);
use IO::Handle;
use Encode qw(decode encode FB_CROAK);
use Unicode::Normalize qw(NFKC);
our @ISA = qw(EPrints::Plugin::Screen);
my @STATES=qw(review retention monitor unknown routine);
my %LABEL=(review=>'Collection quality review',retention=>'Retention appraisal candidate',monitor=>'Lifecycle monitoring',unknown=>'Deposit age unknown',routine=>'Routine stewardship');
my %DECISION=map {$_=>1} qw(pending retain preserve enrich investigate retention_review);
my %FIELDS=(usage=>[qw(eprintid period_start period_end downloads source)],register=>[qw(eprintid decision review_date next_review reviewer reason)]);
my $MAX_INPUT=8*1024*1024;
sub new {
  my ($class,%params)=@_;
  my $self=$class->SUPER::new(%params);
  $self->{actions}=[qw(save_review)];
  $self->{appears}=[{place=>'admin_actions_editorial',position=>1460}];
  return $self;
}
sub can_be_viewed {
  my ($self)=@_;
  my $repo=$self->{repository};
  return 0 unless $repo && $repo->config('nirantara_enabled');
  my $user=$repo->current_user;
  return 0 unless $user;
  my $type=_str($user->get_value('usertype'));
  return 1 if $type eq 'admin';
  # Editors receive archive-wide curation access only when explicitly enabled.
  return $type eq 'editor' && _str($repo->config('nirantara_allow_editor')) eq '1' ? 1 : 0;
}
sub _str { defined $_[0] && !ref($_[0]) ? "$_[0]" : '' }
sub _today {strftime('%Y-%m-%d',gmtime())}
sub _day {
  my ($s)=@_;
  return undef unless defined($s) && $s=~/\A([0-9]{4})-([0-9]{2})-([0-9]{2})\z/;
  my ($y,$m,$d)=($1+0,$2+0,$3+0);
  return undef if $y<1900 || $y>9999 || $m<1 || $m>12 || $d<1;
  my @days=(31,28,31,30,31,30,31,31,30,31,30,31); $days[1]=29 if $y%4==0 && ($y%100!=0 || $y%400==0);
  return undef if $d>$days[$m-1];
  return int(timegm_modern(0,0,0,$d,$m-1,$y)/86400);
}
sub _datepart {
  my $v=_str($_[0]);
  return '' unless $v=~/\A([0-9]{4}-[0-9]{2}-[0-9]{2})(?:[ T][0-9]{2}:[0-9]{2}:[0-9]{2}Z?)?\z/;
  my $d=$1;
  return defined(_day($d)) ? $d : '';
}
sub _limit {
  my ($repo,$key,$default,$maximum,$minimum)=@_;
  my $v=_str($repo->config($key)); $minimum=1 unless defined $minimum;
  return $default unless $v=~/\A[0-9]{1,7}\z/ && $v<=$maximum && $v>=$minimum;
  return 0+$v;
}
sub _value {
  my ($obj,$field)=@_;
  return undef unless $obj->get_dataset->has_field($field);
  return $obj->get_value($field);
}
sub _present {
  my $v=shift;
  return 0 unless defined $v;
  if (ref($v) eq 'ARRAY') { return scalar(grep {_present($_)} @$v)>0 }
  if (ref($v) eq 'HASH') { return scalar(grep {_present($_)} values %$v)>0 }
  return !ref($v) && $v=~/\S/ ? 1 : 0;
}
sub _doi {
  my $s=lc _str($_[0]); $s=~s/^\s+|\s+$//g;
  $s=~s{^(?:https?://(?:dx\.)?doi\.org/|doi:\s*)}{};
  return $s=~m{\A10\.[0-9]{4,9}/\S+\z} ? $s : '';
}
sub _titlekey {
  my $s=lc NFKC(_str($_[0])); $s=~s/[^\p{L}\p{N}]+/ /g; $s=~s/^ +| +$//g;
  return length($s)>=15 ? $s : '';
}
# Strict UTF-8 TSV; one row per archived ID, one common usage period.
# Missing input and missing ID are never interpreted as zero.
sub parse_input {
  my ($kind,$raw,$today)=@_;
  return {error=>'Unknown input kind'} unless exists $FIELDS{$kind};
  return {error=>'Input exceeds 8 MiB'} if length($raw)>$MAX_INPUT;
  my $s=eval {decode('UTF-8',$raw,FB_CROAK)};
  return {error=>'Invalid UTF-8'} if $@;
  $s=~s/^\x{FEFF}//; $s=~s/\r\n/\n/g;
  return {error=>'Control character in input'} if $s=~/[\x00-\x08\x0b-\x1f\x7f]/;
  my @ln=split /\n/,$s,-1; pop @ln if @ln && $ln[-1] eq '';
  my $head=join("\t",@{$FIELDS{$kind}});
  return {error=>'Invalid TSV header'} unless @ln && shift(@ln) eq $head;
  return {error=>'Input exceeds 100000 rows'} if @ln>100000;
  my (%r,$from,$to,$source);
  my $now=_day($today);
  return {error=>'Invalid report date'} unless defined $now;
  for my $i (0..$#ln) {
    my @v=split /\t/,$ln[$i],-1;
    my $line=$i+2;
    return {error=>"Invalid column count at line $line"} unless @v==@{$FIELDS{$kind}};
    my $id=$v[0];
    return {error=>"Invalid or duplicate ID at line $line"} unless $id=~/\A[1-9][0-9]{0,9}\z/ && !exists $r{$id};
    my %x; @x{@{$FIELDS{$kind}}}=@v;
    if ($kind eq 'usage') {
      my ($a,$b)=map {_day($_)} @v[1,2];
      return {error=>"Invalid usage window at line $line"} unless defined($a)&&defined($b)&&$a<=$b&&$b<=$now;
      return {error=>"Invalid downloads or source at line $line"} unless $v[3]=~/\A[0-9]{1,9}\z/ && $v[4]=~/\S/ && length($v[4])<=120;
      ($from,$to,$source)=@v[1,2,4] unless defined $from;
      return {error=>"Mixed periods or sources at line $line"} unless $from eq $v[1] && $to eq $v[2] && $source eq $v[4];
      $x{downloads}=0+$v[3]; $x{days}=$b-$a+1; $x{lag}=$now-$b;
    } else {
      my ($a,$b)=map {_day($_)} @v[2,3];
      return {error=>"Invalid review decision or dates at line $line"} unless $DECISION{$v[1]} && defined($a) && $a<=$now && ($v[3] eq '' || (defined($b)&&$b>=$a));
      return {error=>"Reviewer/reason required at line $line"} unless $v[4]=~/\S/ && length($v[4])<=100 && $v[5]=~/\S/ && length($v[5])<=1000;
    }
    $r{$id}=\%x;
  }
  return {rows=>\%r,loaded=>1,from=>$from,to=>$to,source=>$source};
}
sub read_input {
  my ($repo,$kind,$today)=@_;
  return {error=>'Unknown input type',rows=>{}} unless exists $FIELDS{$kind};
  my $root=_str($repo->config('archiveroot'));
  return {error=>'Archive root unavailable',rows=>{}} unless $root=~m{\A/} && -d $root;
  my $dir="$root/cfg/nirantara-data"; my $path="$dir/$kind.tsv";
  return {rows=>{},loaded=>0} unless -e $dir || -l $dir;
  return {error=>'Unsafe input directory',rows=>{}} if -l $dir || !-d $dir;
  return {rows=>{},loaded=>0} unless -e $path || -l $path;
  return {error=>'Unsafe input file',rows=>{}} if -l $path || !-f $path;
  my $fh;
  return {error=>'Input unreadable',rows=>{}} unless sysopen($fh,$path,O_RDONLY|O_NOFOLLOW);
  my @st=stat($fh);
  if (!@st || !S_ISREG($st[2]) || $st[7]>$MAX_INPUT) { close $fh; return {error=>'Input too large or invalid',rows=>{}}; }
  binmode($fh); my $raw=''; my $chunk;
  while (1) {
    my $n=read($fh,$chunk,65536);
    if (!defined($n) || length($raw)+$n>$MAX_INPUT) { close $fh; return {error=>'Input read failed or too large',rows=>{}}; }
    last unless $n; $raw.=$chunk;
  }
  close $fh; my $r=parse_input($kind,$raw,$today);
  $r->{rows}||={}; return $r;
}
# Web decisions are stored in an archive-private journal. Imported TSV is kept
# intact; the latest web decision takes precedence for the same deposit.
my $JSON=JSON::PP->new->utf8->canonical;
my $MAX_EVENTS=10000;
sub _id_ok { _str($_[0]) =~ /\A[1-9][0-9]{0,9}\z/ }
sub _web_dir {
  my ($repo)=@_; my $root=_str($repo->config('archiveroot'));
  return unless $root=~m{\A/} && -d "$root/cfg" && !-l "$root/cfg";
  my $dir="$root/cfg/nirantara-web";
  return $dir;
}
sub _private_file {
  my ($path,$max)=@_;
  my $fh;
  return unless sysopen($fh,$path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK);
  my @st=stat($fh);
  if (!@st || !S_ISREG($st[2]) || ($st[2]&0007) || $st[7]>$max) {close $fh;return}
  binmode $fh;
  my $raw='';my $chunk;
  while (1) {
    my $n=read($fh,$chunk,65536);
    if (!defined($n) || length($raw)+$n>$max) {close $fh;return}
    last unless $n; $raw.=$chunk;
  }
  close $fh or return;
  return $raw;
}
sub read_web {
  my ($repo,$today)=@_;
  my $empty={rows=>{},entries=>[],history=>{},loaded=>0};
  my $dir=_web_dir($repo);
  return {%$empty,error=>'Web register path unavailable'} unless defined $dir;
  return $empty unless -e $dir || -l $dir;
  return {%$empty,error=>'Unsafe web register directory'} if -l $dir || !-d $dir || ((stat($dir))[2]&0007);
  my $path="$dir/journal.json";
  return {%$empty,loaded=>1} unless -e $path || -l $path;
  my $raw=_private_file($path,$MAX_INPUT);
  return {%$empty,error=>'Web register unreadable or unsafe'} unless defined $raw;
  my $events=eval {$JSON->decode($raw)};
  return {%$empty,error=>'Web register invalid'} unless ref($events) eq 'ARRAY' && @$events<=$MAX_EVENTS;
  my (%latest,%history);my $seq=0;
  for my $e (@$events) {
    $seq++;
    return {%$empty,error=>'Invalid web register entry'} unless ref($e) eq 'HASH' &&
      keys(%$e)==8 && _str($e->{seq}) eq "$seq" &&
      _str($e->{reviewer}) =~ /\Auser:[1-9][0-9]{0,9}\z/ &&
      _str($e->{recorded_at}) =~ /\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z\z/ &&
      substr($e->{recorded_at},0,10) eq _str($e->{review_date});
    my @v=map {_str($e->{$_})} @{$FIELDS{register}};
    return {%$empty,error=>'Invalid web register entry'} if grep {/[\t\r\n]/} @v;
    my $test=parse_input('register',encode('UTF-8',join("\t",@{$FIELDS{register}})."\n".join("\t",@v)."\n"),$today);
    return {%$empty,error=>'Invalid web register entry'} if $test->{error};
    $latest{$e->{eprintid}}=$e;
    push @{$history{$e->{eprintid}}},$e;
  }
  return {rows=>\%latest,entries=>$events,history=>\%history,loaded=>1};
}
sub _revision {
  my ($import,$web)=@_;
  return sha256_hex($JSON->encode([$import,$web]));
}
sub _secret {
  my ($repo)=@_;my $dir=_web_dir($repo);
  return unless $dir && -d $dir && !-l $dir && !((stat($dir))[2]&0007);
  my $secret=_private_file("$dir/form.key",128);
  return unless defined $secret && $secret=~/\A[a-f0-9]{64}\n?\z/;
  $secret=~s/\n\z//;
  return $secret;
}
sub _actor {
  my ($self)=@_;return unless $self->can_be_viewed;
  my $u=$self->{repository}->current_user;
  my $id=_str($u->id);return unless _id_ok($id);
  return "user:$id";
}
sub _token {
  my ($self,$id,$revision,$until)=@_;
  my $actor=$self->_actor;my $key=_secret($self->{repository});
  return unless defined($actor) && defined($key);
  return hmac_sha256_hex(join(':','nirantara-review-v1',$actor,$id,$revision,$until),$key);
}
sub _equal {
  my ($a,$b)=@_;return 0 unless defined($a)&&defined($b)&&length($a)==length($b);
  my $v=0; for my $i (0..length($a)-1) {$v|=ord(substr($a,$i,1))^ord(substr($b,$i,1))}
  return $v==0;
}
sub allow_save_review {
  my ($self)=@_;my $repo=$self->{repository};
  return 0 unless $self->can_be_viewed && ($ENV{REQUEST_METHOD}||'') eq 'POST';
  my ($id,$rev,$until,$token)=map {_str($repo->param($_))} qw(nirantara_edit nirantara_revision nirantara_until nirantara_token);
  return 0 unless _id_ok($id) && $rev=~/\A[a-f0-9]{64}\z/ &&
    $until=~/\A[0-9]{1,12}\z/ && $until>=time && $until<=time+3600 && $token=~/\A[a-f0-9]{64}\z/;
  return _equal($token,$self->_token($id,$rev,$until));
}
sub _archived {
  my ($repo,$id)=@_;
  return 0 unless _id_ok($id);
  my $e=$repo->dataset('eprint')->dataobj($id);
  return $e && _str($e->get_value('eprint_status')) eq 'archive';
}
sub _event_fields {
  my ($repo,$id,$actor,$today)=@_;
  my $reason=_str($repo->param('nirantara_reason'));
  # The register's original TSV contract is single-line.
  $reason=~s/[\t\r\n]+/ /g;$reason=~s/^\s+|\s+$//g;
  my $decision=_str($repo->param('nirantara_decision'));
  my $next=_str($repo->param('nirantara_next'));
  return unless _id_ok($id) && $actor && $DECISION{$decision} && length($reason)<=1000 && $reason=~/\S/ &&
    $reason!~/[\x00-\x1f\x7f]/ && ($next eq '' || (defined(_day($next))&&$next ge $today));
  return {eprintid=>"$id",decision=>$decision,review_date=>$today,next_review=>$next,reviewer=>$actor,reason=>$reason};
}
sub _save_review {
  my ($self)=@_;my $repo=$self->{repository};
  return 'Permission denied or expired form. Reload and try again.' unless $self->allow_save_review;
  my $id=_str($repo->param('nirantara_edit'));my $rev=_str($repo->param('nirantara_revision'));
  my $dir=_web_dir($repo);my $actor=$self->_actor;
  return 'Web register is not writable.' unless $dir && -d $dir && !-l $dir && -w $dir;
  my $lock;
  return 'Web register lock unavailable.' unless sysopen($lock,"$dir/journal.lock",O_RDWR|O_NOFOLLOW|O_NONBLOCK);
  my @st=stat($lock);
  unless (@st && S_ISREG($st[2]) && !($st[2]&0007) && flock($lock,LOCK_EX|LOCK_NB)) {close $lock;return 'Register busy or unsafe. Please retry.'}
  my $err;
  my ($tmp,$fh);
  my $ok=eval {
    my $now=_today();my $event=_event_fields($repo,$id,$actor,$now);
    if (!$event) {$err='Enter an allowed decision, reason (1–1000 characters), and valid next review date.';die "validation\n"}
    unless (_archived($repo,$id)) {$err='Deposit is no longer archived.';die "archive\n"}
    my $web=read_web($repo,$now);my $import=read_input($repo,'register',$now);
    if ($web->{error} || $import->{error}) {$err='Register cannot be read safely; ask the administrator.';die "read\n"}
    unless (_equal($rev,_revision($import->{rows}{$id},$web->{rows}{$id}))) {$err='Review changed since this form was opened. Reopen it before saving.';die "stale\n"}
    if (@{$web->{entries}}>=$MAX_EVENTS) {$err='Journal limit reached; contact the administrator.';die "limit\n"}
    $event->{seq}=scalar(@{$web->{entries}})+1;
    $event->{recorded_at}=strftime('%Y-%m-%dT%H:%M:%SZ',gmtime());
    # Prevent day rollover from creating an inconsistent event.
    if (substr($event->{recorded_at},0,10) ne $now) {$err='UTC date changed; please retry.';die "date\n"}
    push @{$web->{entries}},$event;
    my $raw=$JSON->encode($web->{entries});
    if (length($raw)>$MAX_INPUT) {$err='Journal size limit reached; contact the administrator.';die "limit\n"}
    ($fh,$tmp)=tempfile('.journal-XXXXXX',DIR=>$dir,UNLINK=>0);
    chmod 0640,$tmp or die "permissions\n";
    binmode $fh;print {$fh} $raw or die "write\n";
    $fh->flush or die "flush\n";$fh->sync or die "sync\n";close $fh or die "close\n";undef $fh;
    rename $tmp,"$dir/journal.json" or die "rename\n";undef $tmp;
    1;
  };
  close $fh if defined $fh;unlink $tmp if defined $tmp;close $lock;
  unless ($ok) {$repo->log('NIRANTARA: web review rejected or save failed');return $err||'Save failed; no review was committed.'}
  delete $self->{nirantara_report};
  return undef;
}
sub action_save_review {
  my ($self)=@_;my $repo=$self->{repository};
  my $error=$self->_save_review;
  $self->{processor}->add_message($error?'error':'message',$repo->make_text($error||'Curation review saved.'));
  my $id=_str($repo->param('nirantara_edit'));
  $self->{processor}->{redirect}=$self->_url(_id_ok($id)?(nirantara_edit=>$id):());
}
sub _edit_review {
  my ($self,$w,$r,$id)=@_;my $repo=$self->{repository};
  _el($repo,$w,'a','Back to lifecycle dashboard',href=>$self->_url());
  my ($row)=grep {$_->{id} eq $id} @{$r->{rows}};
  if (!$row) {_el($repo,$w,'p','Archived deposit not found.');return}
  _el($repo,$w,'h3',"Curation review — #$id");
  _el($repo,$w,'p',$row->{title});
  _el($repo,$w,'p','Automated assessment: '.$LABEL{$row->{state}}.' | Indicators: '.(join(', ',sort keys %{$row->{flags}})||'None'));
  my $web=$r->{web};my $imp=$r->{imported};my $n=$row->{note}||{};
  my $history=$web->{history}{$id}||[];
  _el($repo,$w,'h3','Latest decision');
  _table($repo,$w,['Decision','Review date','Next review','Reviewer','Reason'],[[$n->{decision},$n->{review_date},$n->{next_review},$n->{reviewer},$n->{reason}]]);
  my $rev=_revision($imp->{rows}{$id},$web->{rows}{$id});
  my $until=time+1800;my $token=$self->_token($id,$rev,$until);
  if ($web->{error}||$imp->{error}||!$web->{loaded}||!defined($token)||!-w (_web_dir($repo)||'/nonexistent')) {
    _el($repo,$w,'p','Web editing unavailable. Register remains read-only; contact the administrator.',class=>'nirantara-warning');
  } else {
    my $form=$repo->render_form('post',$repo->config('rel_cgipath').'/users/home');
    $w->appendChild($form);$form->setAttribute('class','nirantara-review-form');
    for my $p ([screen=>'Nirantara'],[nirantara_edit=>$id],[nirantara_revision=>$rev],[nirantara_until=>$until],[nirantara_token=>$token]) {
      _el($repo,$form,'input',undef,type=>'hidden',name=>$p->[0],value=>"$p->[1]");
    }
    _el($repo,$form,'label','Decision',for=>'nirantara_decision');
    my $sel=_el($repo,$form,'select',undef,id=>'nirantara_decision',name=>'nirantara_decision');
    my %labels=(pending=>'Pending review',retain=>'Retain',preserve=>'Preserve / follow up',enrich=>'Enrich metadata',investigate=>'Investigate',retention_review=>'Refer for retention appraisal');
    for my $d (qw(pending retain preserve enrich investigate retention_review)) {
      _el($repo,$sel,'option',$labels{$d},value=>$d,($d eq ($n->{decision}||'pending')?(selected=>'selected'):()));
    }
    _el($repo,$form,'label','Reason (required; do not include sensitive personal data)',for=>'nirantara_reason');
    _el($repo,$form,'textarea','',id=>'nirantara_reason',name=>'nirantara_reason',rows=>4,maxlength=>1000,required=>'required');
    _el($repo,$form,'label','Next review date (optional, UTC)',for=>'nirantara_next');
    _el($repo,$form,'input',undef,id=>'nirantara_next',name=>'nirantara_next',type=>'date',min=>$r->{today});
    _el($repo,$form,'p','Saves an advisory decision only. No deposit, document, access permission or formal retention schedule is changed.');
    _el($repo,$form,'button','Save review',type=>'submit',name=>'_action_save_review',value=>'1',class=>'nirantara-export');
  }
  _el($repo,$w,'h3','Web review history (latest 100)');
  my @recent=reverse @$history;splice @recent,100 if @recent>100;
  _table($repo,$w,['Recorded UTC','Decision','Next review','Reviewer','Reason'],[map {[$_->{recorded_at},$_->{decision},$_->{next_review},$_->{reviewer},$_->{reason}]} @recent]);
  _el($repo,$w,'p','Imported register snapshot (separate from web history).');
  my $old=$imp->{rows}{$id};
  _table($repo,$w,['Decision','Review date','Next review','Reviewer','Reason'],$old?[[$old->{decision},$old->{review_date},$old->{next_review},$old->{reviewer},$old->{reason}]]:[]);
}

sub assess {
  my ($r,$u,$today,$policy)=@_;
  my $now=_day($today); my $d=_day($r->{deposited});
  $r->{age_days}=defined($d)&&$d<=$now ? $now-$d : undef;
  my $old=defined($r->{age_days}) && $r->{age_days}>=$policy->{age};
  # Qualifying exposure is based on metadata only, not proof of HTTP/file access.
  my $eligible=$r->{primary}>0 && $r->{configured_public}==$r->{primary};
  $r->{usage}=$u;
  $r->{usage_state}=!$u?'unknown': $u->{days}<$policy->{window} || $u->{lag}>$policy->{lag} ? 'limited_window':
    !defined($d)||$d>_day($u->{period_start})?'partial_exposure': !$eligible?'access_limited':'comparable';
  $r->{flags}{age_unknown}=1 unless defined $r->{age_days};
  my $quality=scalar grep {$_ ne 'age_unknown'} keys %{$r->{flags}};
  if ($quality) { $r->{state}='review'; }
  elsif (!defined $r->{age_days}) { $r->{state}='unknown'; }
  elsif ($old && $r->{usage_state} eq 'comparable' && $u->{downloads}<=$policy->{low}) { $r->{state}='retention'; }
  elsif ($old) { $r->{state}='monitor'; }
  else { $r->{state}='routine'; }
  return $r;
}
sub collect_report {
  my ($repo,$today)=@_; $today||=_today(); die 'Invalid report date' unless defined _day($today);
  my $aa=$repo->dataset('archive')->search; my $dd=$repo->dataset('document')->search;
  my $total=$aa->count; my $dt=$dd->count;
  my $max=_limit($repo,'nirantara_max_records',20000,100000);
  my $md=_limit($repo,'nirantara_max_documents',100000,500000);
  return {error=>'Scan limit exceeded; no partial statistics shown.'} if $total>$max || $dt>$md;
  my $policy={age=>_limit($repo,'nirantara_age_days',1826,36500),window=>_limit($repo,'nirantara_usage_days',365,3650),lag=>_limit($repo,'nirantara_usage_lag_days',90,365,0),low=>_limit($repo,'nirantara_low_downloads',2,1000,0)};
  my $usage=read_input($repo,'usage',$today); my $imported=read_input($repo,'register',$today); my $web=read_web($repo,$today);
  my $reg={rows=>{%{$imported->{rows}},%{$web->{rows}}},loaded=>($imported->{loaded}||$web->{loaded}),error=>($imported->{error}||$web->{error})};
  my (%rows,%doi,%title);
  my $seen=0;
  $aa->map(sub {
    my (undef,undef,$i)=@_; $seen++; die 'Archive grew beyond limit' if $seen>$max;
    my $id=$i->id; die 'Invalid archive ID' unless defined($id) && $id=~/\A[1-9][0-9]{0,9}\z/ && !exists $rows{$id};
    my $title=_str(_value($i,'title')); my $date=_str(_value($i,'date')); my ($year)=$date=~/\A([1-9][0-9]{3})(?:-|\z)/;
    my $type=_str(_value($i,'type'));
    my $r=$rows{$id}={id=>$id,title=>$title,year=>$year||'',type=>$type,deposited=>_datepart(_value($i,'datestamp')),lastmod=>_datepart(_value($i,'lastmod')),flags=>{},primary=>0,volatile=>0,configured_public=>0};
    $r->{flags}{title_missing}=1 unless _present($title);
    $r->{flags}{creator_missing}=1 unless _present(_value($i,'creators')) || _present(_value($i,'corp_creators'));
    $r->{flags}{year_missing}=1 unless $year;
    $r->{flags}{type_missing}=1 unless _present($type);
    my $doi=_doi(_value($i,'doi')) || _doi(_value($i,'id_number'));
    push @{$doi{$doi}},$id if length $doi;
    my $t=_titlekey($title); push @{$title{"$year\t$t"}},$id if $year && length $t;
  });
  my $docseen=0;
  $dd->map(sub {
    my (undef,undef,$doc)=@_; $docseen++; die 'Document dataset grew beyond limit' if $docseen>$md;
    my $id=$doc->get_value('eprintid'); return unless defined($id)&&exists $rows{$id};
    my $r=$rows{$id};
    if ($doc->has_relation(undef,'isVolatileVersionOf')) {$r->{volatile}++;return}
    $r->{primary}++;
    my $main=_str($doc->get_main); my $files=$doc->get_value('files');
    my $hasmain=0;
    if (ref($files) eq 'ARRAY') {
      for my $f (@$files) {
        my $size=_str($f->get_value('filesize'));
        $hasmain=1 if length($main) && _str($f->get_value('filename')) eq $main && $size=~/\A[0-9]+\z/ && $size>0;
      }
    }
    $r->{flags}{missing_registered_main}=1 unless $hasmain;
    my $emb=_str($doc->get_value('date_embargo')); my $sec=_str($doc->get_value('security'));
    $r->{flags}{security_unknown}=1 unless $sec=~/\A(?:public|validuser|staffonly)\z/;
    $r->{configured_public}++ if $sec eq 'public' && $emb eq '' && $hasmain;
    $r->{flags}{embargo_review}=1 if length($emb) && (!defined(_day($emb)) || $emb lt $today || $sec eq 'public');
  });
  return {error=>'Archive changed during scan; refresh and retry.'} if $total!=scalar(keys %rows) || $dt!=$docseen;
  for my $pair ([\%doi,'duplicate_doi'],[\%title,'similar_title_year']) {
    my ($g,$flag)=@$pair;
    for my $ids (values %$g) { next unless @$ids>1; $rows{$_}{flags}{$flag}=1 for @$ids; }
  }
  my %counts=map {$_=>0} @STATES; my (%flags,%types);
  my ($known,$comparable,$registered,$due,$unknown_ids,$unknown_register)=(0,0,0,0,0,0);
  my @rows;
  for my $id (sort {$b<=>$a} keys %rows) {
    my $r=$rows{$id}; $r->{flags}{metadata_only}=1 unless $r->{primary};
    assess($r,$usage->{rows}{$id},$today,$policy);
    $r->{note}=$reg->{rows}{$id};
    if ($r->{note}) { $registered++; $due++ if $r->{note}{next_review} ne '' && $r->{note}{next_review} le $today; }
    $known++ if $r->{usage}; $comparable++ if $r->{usage_state} eq 'comparable';
    $counts{$r->{state}}++; $flags{$_}++ for keys %{$r->{flags}};
    $types{$r->{type}||'Unknown'}{$r->{state}}++; push @rows,$r;
  }
  $unknown_ids++ for grep {!exists $rows{$_}} keys %{$usage->{rows}};
  $unknown_register++ for grep {!exists $rows{$_}} keys %{$reg->{rows}};
  return {rows=>\@rows,total=>$total,counts=>\%counts,flags=>\%flags,types=>\%types,today=>$today,policy=>$policy,usage=>$usage,register=>$reg,imported=>$imported,web=>$web,usage_known=>$known,comparable=>$comparable,registered=>$registered,due=>$due,unknown_usage_ids=>$unknown_ids,unknown_register_ids=>$unknown_register};
}
sub _report {
  my ($self)=@_; return $self->{nirantara_report} if exists $self->{nirantara_report};
  my $r=eval {collect_report($self->{repository})};
  if (!$r) {$self->{repository}->log('NIRANTARA: report scan failed; no partial results');$r={error=>'Report unavailable. Check repository error log.'}}
  return $self->{nirantara_report}=$r;
}
sub _filter {my $f=_str($_[0]{repository}->param('nirantara_filter'));return (exists $LABEL{$f}||$f eq 'registered'||$f eq 'due'||$f eq 'preservation')?$f:'all'}
sub filtered {
  my ($r,$f)=@_;
  return grep { $f eq 'all' || $f eq $_->{state} || ($f eq 'registered' && $_->{note}) || ($f eq 'preservation' && ($_->{flags}{missing_registered_main} || ($_->{note} && $_->{note}{decision} eq 'preserve'))) || ($f eq 'due' && $_->{note} && $_->{note}{next_review} ne '' && $_->{note}{next_review} le $r->{today}) } @{$r->{rows}};
}
sub _url {
  my ($self,%q)=@_;my $url=$self->{repository}->config('rel_cgipath').'/users/home?screen=Nirantara';
  for my $k (sort keys %q) {my $v=_str($q{$k});die 'Invalid URL parameter' unless ($k eq 'nirantara_filter' && ($v eq 'all'||exists $LABEL{$v}||$v eq 'registered'||$v eq 'due'||$v eq 'preservation')) || ($k eq 'nirantara_page'&&$v=~/\A[1-9][0-9]{0,5}\z/) || ($k eq 'nirantara_format'&&$v eq 'csv') || ($k eq 'nirantara_edit'&&_id_ok($v));$url.="&$k=$v";}
  return $url;
}
sub _el {
  my ($repo,$parent,$tag,$text,%attrs)=@_;my $n=$repo->make_element($tag,%attrs);
  $n->appendChild($repo->make_text("$text")) if defined $text;$parent->appendChild($n);return $n;
}
sub _table {
  my ($repo,$parent,$heads,$rows)=@_;
  my $t=_el($repo,_el($repo,$parent,'div',undef,class=>'nirantara-scroll'),'table',undef,class=>'nirantara-table');
  my $h=_el($repo,_el($repo,$t,'thead',undef),'tr',undef);
  _el($repo,$h,'th',$_,scope=>'col') for @$heads;
  my $b=_el($repo,$t,'tbody',undef);
  for my $r (@$rows) {my $tr=_el($repo,$b,'tr',undef);for my $cell (@$r) {if (ref($cell)) {my $td=_el($repo,$tr,'td',undef);$td->appendChild($cell)} else {_el($repo,$tr,'td',defined($cell)?$cell:'—')}}}
}
sub _pct {$_[1]?sprintf('%.2f%%',100*$_[0]/$_[1]):'N/A'}
sub render {
  my ($self)=@_;my $repo=$self->{repository};my $frag=$repo->make_doc_fragment;return $frag unless $self->can_be_viewed;
  my $r=$self->_report;my $w=_el($repo,$frag,'div',undef,class=>'nirantara');
  _el($repo,$w,'h2','NIRANTARA | Collection lifecycle assessment');
  _el($repo,$w,'p','Advisory review of published deposits. No record, file, access permission or retention schedule is changed by this report.');
  if ($r->{error}) {_el($repo,$w,'p',$r->{error},class=>'nirantara-warning');return $frag}
  _el($repo,$w,'p',"Archive: $r->{total} · As of $r->{today} UTC",class=>'nirantara-meta');
  my $edit=_str($repo->param('nirantara_edit'));
  if (_id_ok($edit)) {$self->_edit_review($w,$r,$edit);return $frag}
  my $cards=_el($repo,$w,'div',undef,class=>'nirantara-cards');
  for my $s (@STATES) {
    my $c=_el($repo,$cards,'a',undef,class=>"nirantara-card nirantara-$s",href=>$self->_url(nirantara_filter=>$s));
    _el($repo,$c,'span',$LABEL{$s});_el($repo,$c,'strong',$r->{counts}{$s});_el($repo,$c,'small',_pct($r->{counts}{$s},$r->{total}).' of archive');
  }
  my $p=$r->{policy};
  _el($repo,$w,'h3','Evidence and appraisal policy');
  _el($repo,$w,'p',"Illustrative screening thresholds: archive age at least $p->{age} days; explicit downloads at most $p->{low} over at least $p->{window} days, ending within $p->{lag} days of today. These are configurable review criteria, not a legal retention schedule.");
  _el($repo,$w,'p','Retention appraisal requires complete metadata checks, a mature deposit and comparable reported usage with all primary documents configured public and no embargo. Local file/HTTP access and actual exposure history are not verified; use AKSARA for local file readiness. Metadata-only deposits and possible duplicates can be legitimate.');
  my $u=$r->{usage}; my $g=$r->{register};
  _table($repo,$w,['Evidence','Coverage'],[
    ['Usage input',$u->{error}||($u->{loaded}?'Imported snapshot — operator-supplied':'Not supplied — unknown, not zero')],
    ['Usage period',defined($u->{from})?"$u->{from} to $u->{to}":'Not supplied'],
    ['Usage source',$u->{source}||'Not supplied'],
    ['Deposits with explicit usage',$r->{usage_known}.' / '.$r->{total}],
    ['Comparable under screening rules',$r->{comparable}],
    ['Usage IDs outside current archive',$r->{unknown_usage_ids}],
    ['Curation register',$g->{error}||($g->{loaded}?'Imported / web reviewer records':'Not supplied')],
    ['Register IDs outside current archive',$r->{unknown_register_ids}],
  ]);
  _el($repo,$w,'h3','Curation register');
  my $lookup=_el($repo,$w,'form',undef,method=>'get',action=>$repo->config('rel_cgipath').'/users/home',class=>'nirantara-lookup');
  _el($repo,$lookup,'input',undef,type=>'hidden',name=>'screen',value=>'Nirantara');
  _el($repo,$lookup,'label','Find a deposit by ID',for=>'nirantara_lookup');
  _el($repo,$lookup,'input',undef,type=>'text',id=>'nirantara_lookup',name=>'nirantara_edit',inputmode=>'numeric',pattern=>'[1-9][0-9]{0,9}',maxlength=>10,required=>'required');
  _el($repo,$lookup,'button','Open review',type=>'submit',class=>'nirantara-export');
  my $links=_el($repo,$w,'div',undef,class=>'nirantara-nav');
  _el($repo,$links,'a',"Registered reviews ($r->{registered})",href=>$self->_url(nirantara_filter=>'registered'));
  _el($repo,$links,'a',"Due for review ($r->{due})",href=>$self->_url(nirantara_filter=>'due'));
  my @preserve=filtered($r,'preservation');
  _el($repo,$links,'a',"Preservation follow-up (".scalar(@preserve).")",href=>$self->_url(nirantara_filter=>'preservation'));
  _el($repo,$w,'p','Click an item ID to open the curation form and review history. Human decisions remain separate from the automated screening category. They do not grant deletion authority or override the measured indicators.');
  _el($repo,$w,'h3','Overlapping collection indicators');
  _table($repo,$w,['Indicator','Deposits'],[map {my $k=$_;my $name=$k;$name=~s/_/ /g;[$name,$r->{flags}{$k}]} sort keys %{$r->{flags}}]);
  _el($repo,$w,'h3','Lifecycle assessment by deposit type');
  _table($repo,$w,['Type',map {$LABEL{$_}} @STATES],[map {my $k=$_;[$k,map {$r->{types}{$k}{$_}||0} @STATES]} sort keys %{$r->{types}}]);
  my $f=$self->_filter;my @rows=filtered($r,$f);
  my $nav=_el($repo,$w,'div',undef,class=>'nirantara-nav');
  _el($repo,$nav,'a','All deposits',href=>$self->_url());
  _el($repo,$nav,'a','Export filtered assessment CSV',class=>'nirantara-export',href=>$self->_url(nirantara_filter=>$f,nirantara_format=>'csv'));
  my $page=_str($repo->param('nirantara_page'));$page=1 unless $page=~/\A[1-9][0-9]{0,5}\z/;
  my $pages=@rows?int((@rows+99)/100):1;$page=$pages if $page>$pages;
  my $start=($page-1)*100;my $end=$start+99;$end=$#rows if $end>$#rows;
  _el($repo,$w,'h3','Assessment detail — '.($LABEL{$f}||$f));
  _el($repo,$w,'p',scalar(@rows)." matches · Page $page / $pages");
  _table($repo,$w,['ID','Title','Type','Published year','Archived date','Age (days)','Downloads / evidence','Screening','Indicators','Reviewer decision','Next review','Reason'],[
    map {my $n=$_->{note}||{};[do {my $a=$repo->make_element('a',href=>$self->_url(nirantara_edit=>$_->{id}));$a->appendChild($repo->make_text($_->{id}.' · Review'));$a},$_->{title},$_->{type},$_->{year},$_->{deposited},$_->{age_days},($_->{usage}?$_->{usage}{downloads}:'Unknown').' / '.$_->{usage_state},$LABEL{$_->{state}},join('; ',sort keys %{$_->{flags}}),$n->{decision},$n->{next_review},$n->{reason}]} (@rows?@rows[$start..$end]:())
  ]);
  my $pager=_el($repo,$w,'div',undef,class=>'nirantara-nav');
  _el($repo,$pager,'a','Previous',href=>$self->_url(nirantara_filter=>$f,nirantara_page=>$page-1)) if $page>1;
  _el($repo,$pager,'a','Next',href=>$self->_url(nirantara_filter=>$f,nirantara_page=>$page+1)) if $page<$pages;
  my $footer=_el($repo,$w,'div',undef,class=>'nirantara-credit');
  _el($repo,$footer,'p','Developed by the Difoss Development Team · Lead Developer: Dwi Fajar Saputra · LGPL-3.0-only');
  for my $l (['Difoss website','https://holding.setiadifoss.org'],['Support','mailto:halo@setiadifoss.org'],['Subscribe on YouTube','https://youtube.com/@difoss']) {_el($repo,$footer,'a',$l->[0],href=>$l->[1]);}
  return $frag;
}
sub csv_cell {
  my $s=_str($_[0]);$s="'".$s if $s=~/\A[\s\x00-\x1f]*[=+\-\@]/ || $s=~/\A[\t\r\n]/;$s=~s/"/""/g;return '"'.$s.'"';
}
sub csv_bytes {
  my ($r,$f)=@_;my @lines=(join(',',map {csv_cell($_)} qw(eprintid title type publication_year archive_date last_modified age_days primary_documents volatile_documents configured_public_primary downloads usage_state period_start period_end usage_source screening_category flags reviewer_decision review_date next_review reviewer reason report_date_utc age_threshold_days window_threshold_days usage_lag_days low_download_threshold)));
  for my $x (filtered($r,$f)) {
    my $u=$x->{usage}||{};my $n=$x->{note}||{};my $p=$r->{policy};
    push @lines,join(',',map {csv_cell($_)} ($x->{id},$x->{title},$x->{type},$x->{year},$x->{deposited},$x->{lastmod},$x->{age_days},$x->{primary},$x->{volatile},$x->{configured_public},$u->{downloads},$x->{usage_state},$u->{period_start},$u->{period_end},$u->{source},$x->{state},join(';',sort keys %{$x->{flags}}),$n->{decision},$n->{review_date},$n->{next_review},$n->{reviewer},$n->{reason},$r->{today},$p->{age},$p->{window},$p->{lag},$p->{low}));
  }
  return encode('UTF-8',"\x{FEFF}".join("\r\n",@lines)."\r\n");
}
sub wishes_to_export {
  my ($self)=@_;return 0 unless $self->can_be_viewed && _str($self->{repository}->param('nirantara_format')) eq 'csv';
  return 0 if $self->_report->{error};
  EPrints::Apache::AnApache::header_out($self->{repository}->request,'Content-Disposition'=>'attachment; filename=nirantara-lifecycle.csv');
  return 1;
}
sub export_mimetype {'text/csv; charset=UTF-8'}
sub export {my ($self)=@_;return unless $self->can_be_viewed;my $r=$self->_report;return if $r->{error};print csv_bytes($r,$self->_filter);}
1;
