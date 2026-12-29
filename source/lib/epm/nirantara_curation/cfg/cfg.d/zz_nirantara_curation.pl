# SPDX-License-Identifier: LGPL-3.0-only
# NIRANTARA advisory lifecycle assessment; archive-specific.
$c->{nirantara_enabled}=1;
# Allow Editor accounts to review this archive, including export and web register.
# Set to 0 in a later-loading archive-local cfg.d file for admin-only access.
$c->{nirantara_allow_editor}=1;
$c->{plugins}->{"Screen::Nirantara"}->{params}->{disable}=0;
$c->{nirantara_max_records}=20000;
$c->{nirantara_max_documents}=100000;
# Illustrative screening thresholds; NOT a retention schedule.
$c->{nirantara_age_days}=1826;
$c->{nirantara_usage_days}=365;
$c->{nirantara_usage_lag_days}=90;
$c->{nirantara_low_downloads}=2;
