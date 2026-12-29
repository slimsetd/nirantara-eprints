use strict;
use warnings;
use utf8;
use Test::More;
use FindBin;
use File::Temp qw(tempdir);
use File::Path qw(make_path);
use Encode qw(encode);
use lib "$FindBin::Bin/stubs","$FindBin::Bin/../source/lib/plugins";
use EPrints::Plugin::Screen::Nirantara;
my $P='EPrints::Plugin::Screen::Nirantara';
my $today='2026-12-27';
my $uh="eprintid\tperiod_start\tperiod_end\tdownloads\tsource\n";
my $rh="eprintid\tdecision\treview_date\tnext_review\treviewer\treason\n";
my $usage=$uh."1\t2025-12-27\t2026-12-26\t0\tIRStats2 verified export\n2\t2025-12-27\t2026-12-26\t9\tIRStats2 verified export\n3\t2025-12-27\t2026-12-26\t1\tIRStats2 verified export\n5\t2025-12-27\t2026-12-26\t0\tIRStats2 verified export\n8\t2025-12-27\t2026-12-26\t0\tIRStats2 verified export\n999\t2025-12-27\t2026-12-26\t0\tIRStats2 verified export\n";
my $register=$rh."2\tretain\t2026-12-01\t2026-12-27\tReviewer A\tResearch value\n999\tpending\t2026-12-01\t\tReviewer A\tExternal ID\n";
my $parse=$P->can('parse_input');my $day=$P->can('_day');
ok(defined $day->('2024-02-29'),'valid leap day');
ok(!defined $day->('2025-02-29'),'invalid leap day');
ok(!defined $day->('2026-04-31'),'invalid day');
ok(!defined $day->('2026-12'),'partial date invalid');
my $u=$parse->('usage',$usage,$today);is($u->{rows}{1}{downloads},0,'explicit zero preserved');is($u->{rows}{1}{days},365,'365 day inclusive window');
ok(!exists $u->{rows}{4},'missing ID distinct from zero');
ok($parse->('usage',$usage."1\t2025-12-27\t2026-12-26\t2\tIRStats2 verified export\n",$today)->{error},'duplicate ID blocked');
ok($parse->('usage',$usage."90\t2025-12-27\t2026-12-26\t2\tOther\n",$today)->{error},'mixed source blocked');
ok($parse->('usage',$uh."1\t2026-01-01\t2027-01-01\t0\tx\n",$today)->{error},'future end rejected');
ok($parse->('usage',$uh."1\t2025-12-27\t2026-12-26\t-1\tx\n",$today)->{error},'negative download rejected');
ok($parse->('usage',$uh."1\t2025-12-27\t2026-12-26\t\tx\n",$today)->{error},'blank count rejected');
ok($parse->('usage',"bad\n",$today)->{error},'bad header');
ok($parse->('usage',$uh."\xff",$today)->{error},'invalid UTF8');
ok($parse->('register',$rh."2\tdestroy\t2026-12-01\t\ta\tb\n",$today)->{error},'delete decision forbidden');
ok($parse->('register',$rh."2\tretain\t2026-12-01\t2026-11-30\ta\tb\n",$today)->{error},'next review before review blocked');
ok($parse->('register',$rh."2\tretain\t2026-12-01\t\ta\t\n",$today)->{error},'reason required');
is($parse->('register',$register,$today)->{rows}{2}{decision},'retain','valid register');
{
 package MockItem;
 sub new {my ($c,%h)=@_;bless \%h,$c}
 sub id {$_[0]{id}}
 sub get_value {$_[0]{$_[1]}}
 sub get_dataset {bless {},'MockDataset'}
 sub get_main {$_[0]{main}}
 sub has_relation {$_[0]{volatile}||0}
 package MockDataset;
 sub has_field {$_[1] ne 'doi'}
 sub search {bless {a=>$_[0]{a}},'MockList'}
 sub dataobj {my ($s,$id)=@_;my ($x)=grep {$_->id eq $id} @{$s->{a}||[]};return $x}
 package MockList;
 sub count {scalar @{$_[0]{a}}}
 sub map {my ($s,$f)=@_;$f->(undef,undef,$_) for @{$s->{a}}}
 package MockNode;
 sub appendChild {push @{$_[0]{children}},$_[1]}
 sub setAttribute {$_[0]{attrs}{$_[1]}=$_[2]}
 package EPrints::Apache::AnApache;
 sub header_out {my ($request,$name,$value)=@_;$request->{headers}{$name}=$value}
 package MockRepo;
 sub new {my ($c,%h)=@_;bless \%h,$c}
 sub dataset {bless {a=>$_[0]{sets}{$_[1]}},'MockDataset'}
 sub config {$_[0]{cfg}{$_[1]}}
 sub current_user {$_[0]{user}}
 sub param {$_[0]{params}{$_[1]}}
 sub request {$_[0]{request}||={}}
 sub make_doc_fragment {bless {children=>[]},'MockNode'}
 sub make_element {my ($s,$t,%a)=@_;bless {tag=>$t,attrs=>\%a,children=>[]},'MockNode'}
 sub make_text {my ($s,$t)=@_;bless {text=>$t},'MockNode'}
 sub log {}
 sub render_form {my ($s,$method,$dest)=@_;$s->make_element('form',method=>$method,action=>$dest)}
}
my $root=tempdir(CLEANUP=>1);make_path("$root/cfg/nirantara-data");
sub put {my ($name,$data)=@_;open my $fh,'>:raw',"$root/cfg/nirantara-data/$name.tsv" or die $!;print {$fh} $data;close $fh;}
put('usage',$usage);put('register',$register);
my @items=map {MockItem->new(id=>$_, title=>"Distinct lifecycle example $_",type=>'article',date=>'2010-01-01',datestamp=>'2018-01-01 00:00:00',lastmod=>'2026-01-01 00:00:00',creators=>[{name=>{family=>'Author'}}])} 1..10;
$items[2]{datestamp}='2026-02-01 00:00:00'; # current deposit, old publication
$items[4]{title}='Shared title for possible duplicates';$items[5]{title}=$items[4]{title};
$items[4]{id_number}='https://doi.org/10.1234/ABC';$items[5]{id_number}='doi:10.1234/abc';
$items[6]{datestamp}='';$items[9]{title}='=HYPERLINK("example")';
my @docs=map {MockItem->new(id=>$_,eprintid=>$_,security=>$_==8?'staffonly':'public',main=>'main.pdf',files=>[MockItem->new(filename=>'main.pdf',filesize=>100)])} grep {$_!=9} 1..10;
push @docs,MockItem->new(id=>100,eprintid=>1,volatile=>1),MockItem->new(id=>101,eprintid=>999);
my $repo=MockRepo->new(sets=>{archive=>\@items,document=>\@docs},cfg=>{archiveroot=>$root,nirantara_enabled=>1,nirantara_allow_editor=>1,rel_cgipath=>'/cgi'},user=>MockItem->new(usertype=>'admin'));
my $r=$P->can('collect_report')->($repo,$today);
ok(!$r->{error},'report collected');
is($r->{total},10,'archive count');
my %by=map {$_->{id}=>$_} @{$r->{rows}};
is($r->{counts}{retention},1,'only one mature low-use comparable candidate');
is($by{1}{state},'retention','retention candidate');
is($by{1}{primary},1,'volatile excluded');
is($by{1}{volatile},1,'volatile counted');
is($by{2}{state},'monitor','mature high usage monitor');
is($by{3}{state},'routine','publication age never substitutes for deposit age');
is($by{3}{usage_state},'partial_exposure','not present entire usage window');
is($by{4}{state},'monitor','unknown usage never treated as zero');
is($by{4}{usage_state},'unknown','unknown usage status');
is($by{5}{state},'review','quality review before retention');
ok($by{5}{flags}{duplicate_doi},'DOI normalization');
ok($by{6}{flags}{similar_title_year},'title year candidates');
is($by{7}{state},'unknown','unknown accession date');
is($by{8}{usage_state},'access_limited','restricted access suppresses low-use appraisal');
is($by{8}{state},'monitor','restricted not candidate');
ok($by{9}{flags}{metadata_only},'metadata only flag');
is($r->{registered},1,'register matches archive only');
is($r->{due},1,'review due today');
is($r->{unknown_usage_ids},1,'unmatched usage ID');
is($r->{unknown_register_ids},1,'unmatched register ID');
is($r->{usage_known},5,'explicit usage matched');
is($r->{comparable},3,'comparable rules exclude restricted and newly archived');
my $sum=0;$sum+=$_ for values %{$r->{counts}};is($sum,$r->{total},'exclusive categories sum');
my $csv=$P->can('csv_bytes')->($r,'all');
like($csv,qr/^\xEF\xBB\xBF/,'UTF-8 BOM');
like($csv,qr/"'=HYPERLINK\(""example""\)"/,'formula neutralization');
like($csv,qr/Research value/,'review reason exported');
my @filtered=$P->can('filtered')->($r,'due');is(scalar @filtered,1,'due filter');
$by{2}{note}{decision}='preserve';
my @preserve=$P->can('filtered')->($r,'preservation');
is(scalar @preserve,1,'preservation follow-up includes reviewer preserve decision');
$by{2}{note}{decision}='retain';

my $screen=$P->new(repository=>$repo);
ok($screen->can_be_viewed,'admin permitted');
$screen->{nirantara_report}=$r;
ok(eval {$screen->render;1},'DOM render passes');
is($screen->_url(nirantara_filter=>'retention'),'/cgi/users/home?screen=Nirantara&nirantara_filter=retention','valid URL');
is($screen->_url(nirantara_filter=>'preservation'),'/cgi/users/home?screen=Nirantara&nirantara_filter=preservation','preservation filter URL');
ok(!eval {$screen->_url(nirantara_filter=>'x&y');1},'unsafe URL rejected');
$repo->{user}=MockItem->new(id=>8,usertype=>'editor');ok($screen->can_be_viewed,'editor permitted');
$repo->{params}={nirantara_format=>'csv'};
ok($screen->wishes_to_export,'editor CSV permitted');
is($repo->request->{headers}{'Content-Disposition'},'attachment; filename=nirantara-lifecycle.csv','editor CSV attachment header');
my $out='';
{local *STDOUT;open STDOUT,'>',\$out or die $!;$screen->export}
like($out,qr/Research value/,'editor CSV contains authorized review evidence');
ok(@{$screen->render->{children}},'editor dashboard renders');
for my $role ('user','minuser','custom','') {
  $repo->{user}=MockItem->new(id=>9,usertype=>$role);
  ok(!$screen->can_be_viewed,"role '$role' denied");
  ok(!$screen->wishes_to_export,"role '$role' CSV denied");
  is(scalar @{$screen->render->{children}},0,"role '$role' dashboard empty");
  $out='';{local *STDOUT;open STDOUT,'>',\$out or die $!;$screen->export}
  is($out,'',"role '$role' direct export produces no CSV");
}
$repo->{user}=MockItem->new(id=>8,usertype=>'editor');
for my $setting (0,undef,'yes',2) {
  $repo->{cfg}{nirantara_allow_editor}=$setting;
  ok(!$screen->can_be_viewed,'editor disabled or invalid setting denied');
  ok(!$screen->wishes_to_export,'editor opt-out blocks CSV');
}
$repo->{user}=MockItem->new(id=>7,usertype=>'admin');
ok($screen->can_be_viewed,'admin unaffected by editor opt-out');
$repo->{cfg}{nirantara_allow_editor}=1;
$repo->{user}=MockItem->new(id=>8,usertype=>'editor');
$repo->{cfg}{nirantara_enabled}=0;
ok(!$screen->can_be_viewed,'disabled archive denies editor');
$repo->{cfg}{nirantara_enabled}=1;
$repo->{params}={};
$repo->{user}=undef;ok(!$screen->can_be_viewed,'anonymous denied');
$repo->{user}=MockItem->new(usertype=>'admin');$repo->{cfg}{nirantara_enabled}=0;ok(!$screen->can_be_viewed,'disabled archive denied');
$repo->{cfg}{nirantara_enabled}=1;
$repo->{cfg}{nirantara_max_records}=1;ok($P->can('collect_report')->($repo,$today)->{error},'scan limit fail closed');delete $repo->{cfg}{nirantara_max_records};
put('usage',"bad\n");my $bad=$P->can('collect_report')->($repo,$today);is($bad->{counts}{retention},0,'invalid usage suppresses all candidates');ok($bad->{usage}{error},'malformed input visible');
unlink "$root/cfg/nirantara-data/usage.tsv";my $missing=$P->can('collect_report')->($repo,$today);is($missing->{usage_known},0,'missing input unknown');is($missing->{counts}{retention},0,'no inferred zero');
symlink('/etc/passwd',"$root/cfg/nirantara-data/usage.tsv") or die $!;ok($P->can('read_input')->($repo,'usage',$today)->{error},'symlink refused');
my $a=$P->can('assess');
my $pol={age=>1826,window=>365,lag=>90,low=>2};
my $q={deposited=>'2010-01-01',primary=>1,configured_public=>1,flags=>{}};
my $short={%{$u->{rows}{1}},days=>364};is($a->({%$q,flags=>{}},$short,$today,$pol)->{state},'monitor','short usage window not candidate');
my $stale={%{$u->{rows}{1}},lag=>91};is($a->({%$q,flags=>{}},$stale,$today,$pol)->{state},'monitor','stale usage period not candidate');
my $emptyrepo=MockRepo->new(sets=>{archive=>[],document=>[]},cfg=>{archiveroot=>$root});
is($P->can('collect_report')->($emptyrepo,$today)->{total},0,'empty archive safe');
# Version 0.2.0: real local filesystem, mocked repository and HTTP params.
my $dir="$root/cfg/nirantara-web";mkdir $dir,0700 or die $!;
sub private_file {my ($name,$content)=@_;open my $fh,'>:raw',"$dir/$name" or die $!;chmod 0600,"$dir/$name";print {$fh} $content;close $fh;}
private_file('journal.lock','');private_file('form.key',('a'x64)."\n");
$repo->{sets}{eprint}=\@items;
$_->{eprint_status}='archive' for @items;
$repo->{user}=MockItem->new(id=>7,usertype=>'admin');
my $now=$P->can('_today')->();
my $new=$P->can('read_web')->($repo,$now);ok($new->{loaded}&&!@{$new->{entries}},'empty private journal');
my $im=$P->can('read_input')->($repo,'register',$now);
my $rev=$P->can('_revision')->($im->{rows}{2},undef);
my $until=time+120;
my $token=$screen->_token(2,$rev,$until);
ok($token=~/^[a-f0-9]{64}$/,'signed review form');
$repo->{params}={nirantara_edit=>2,nirantara_revision=>$rev,nirantara_until=>$until,nirantara_token=>$token,nirantara_decision=>'enrich',nirantara_reason=>'Periksa metadata & abstrak',nirantara_next=>$now};
{
 local $ENV{REQUEST_METHOD}='GET';ok(!$screen->allow_save_review,'GET rejected');
}
local $ENV{REQUEST_METHOD}='POST';
ok($screen->allow_save_review,'valid admin POST');
$repo->{user}=MockItem->new(id=>8,usertype=>'admin');ok(!$screen->allow_save_review,'token bound to reviewer');
$repo->{user}=MockItem->new(id=>7,usertype=>'user');ok(!$screen->allow_save_review,'ordinary user cannot reuse valid token');
$repo->{user}=MockItem->new(id=>8,usertype=>'editor');ok(!$screen->allow_save_review,'editor cannot reuse admin token');
$repo->{user}=MockItem->new(id=>7,usertype=>'admin');
$repo->{params}{nirantara_token}='b'x64;ok(!$screen->allow_save_review,'bad token denied');
$repo->{params}{nirantara_token}=$token;
$repo->{params}{nirantara_until}=time-1;ok(!$screen->allow_save_review,'expired form denied');
$repo->{params}{nirantara_until}=$until;
$repo->{params}{nirantara_decision}='delete';ok($screen->_save_review,'invalid decision refused');
$repo->{params}{nirantara_decision}='enrich';
$repo->{params}{nirantara_next}='2021-01-01';ok($screen->_save_review,'past next-review date refused');
$repo->{params}{nirantara_next}=$now;
$items[1]{eprint_status}='buffer';ok($screen->_save_review,'not archived refused');
$items[1]{eprint_status}='archive';
ok(!defined($screen->_save_review),'first web review saved');
my $saved=$P->can('read_web')->($repo,$now);
is($saved->{rows}{2}{decision},'enrich','latest decision persisted');
is($saved->{rows}{2}{reviewer},'user:7','trusted actor identity');
is(scalar @{$saved->{history}{2}},1,'first history event');
ok($screen->_save_review,'stale/replayed form refused');
my $combined=$P->can('collect_report')->($repo,$now);
my ($row)=grep {$_->{id}==2} @{$combined->{rows}};
is($row->{note}{decision},'enrich','web note overrides imported snapshot');
is($combined->{imported}{rows}{2}{decision},'retain','original imported note intact');
like($P->can('csv_bytes')->($combined,'all'),qr/Periksa metadata/,'web decision exported');
$screen->{nirantara_report}=$combined;
ok(eval {$screen->render;1},'review form renders with history');
my $nextrev=$P->can('_revision')->($im->{rows}{2},$saved->{rows}{2});
$repo->{user}=MockItem->new(id=>8,usertype=>'editor');
$repo->{params}{nirantara_revision}=$nextrev;$repo->{params}{nirantara_token}=$screen->_token(2,$nextrev,$until);
ok($screen->allow_save_review,'editor signed POST permitted');
{local $ENV{REQUEST_METHOD}='GET';ok(!$screen->allow_save_review,'editor GET blocked')}
$repo->{cfg}{nirantara_allow_editor}=0;
ok(!$screen->allow_save_review,'editor opt-out revokes outstanding signed form');
ok($screen->_save_review,'editor direct write denied following opt-out');
$repo->{cfg}{nirantara_allow_editor}=1;
$repo->{user}=MockItem->new(id=>8,usertype=>'user');
ok(!$screen->allow_save_review,'demoted editor token denied');
ok($screen->_save_review,'demoted editor direct write denied');
$repo->{user}=undef;
ok(!$screen->allow_save_review,'anonymous POST denied');
ok($screen->_save_review,'anonymous direct write denied');
is(scalar @{$P->can('read_web')->($repo,$now)->{history}{2}},1,'unauthorized writes leave history unchanged');
$repo->{user}=MockItem->new(id=>8,usertype=>'editor');
ok($screen->allow_save_review,'authorized editor may submit own valid form');
$repo->{params}{nirantara_decision}='preserve';$repo->{params}{nirantara_reason}="Pemeriksaan lanjutan — selesai";$repo->{params}{nirantara_next}='';
ok(!defined($screen->_save_review),'second review saved');
my $second=$P->can('read_web')->($repo,$now);
is(scalar @{$second->{history}{2}},2,'both historical decisions retained');
is($second->{rows}{2}{reason},"Pemeriksaan lanjutan — selesai",'Unicode roundtrip');
is($second->{rows}{2}{decision},'preserve','new latest decision');
is($second->{rows}{2}{reviewer},'user:8','editor review records authenticated actor');
is($second->{history}{2}[0]{reviewer},'user:7','previous admin review preserved');
my $editor_report=$P->can('collect_report')->($repo,$now);
like($P->can('csv_bytes')->($editor_report,'preservation'),qr/user:8/,'editor decision appears in filtered CSV');
ok($screen->_save_review,'editor replay refused');
open my $hold,'+<',"$dir/journal.lock" or die $!;flock($hold,2) or die $!;
$nextrev=$P->can('_revision')->($im->{rows}{2},$second->{rows}{2});
$repo->{params}{nirantara_revision}=$nextrev;$repo->{params}{nirantara_token}=$screen->_token(2,$nextrev,$until);
like($screen->_save_review,qr/busy/,'concurrent writer refused');close $hold;
private_file('journal.json','broken');ok($P->can('read_web')->($repo,$now)->{error},'broken journal detected');
ok($screen->_save_review,'broken journal never overwritten');
unlink "$dir/journal.json";symlink('/etc/passwd',"$dir/journal.json") or die $!;
ok($P->can('read_web')->($repo,$now)->{error},'journal symlink refused');
ok($screen->_save_review,'symlink write refused');
unlink "$dir/form.key";ok(!$screen->allow_save_review,'missing secret fails closed');
done_testing();
