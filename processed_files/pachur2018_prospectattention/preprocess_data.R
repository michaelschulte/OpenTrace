#!/usr/bin/env Rscript
# Pachur, Schulte-Mecklenbeck, Murphy & Hertwig (2018). Prospect theory
# reflects selective allocation of attention. JEP:General 147(2), 147-169.
# MouselabWEB risky choice, two experiments. Converts the OSF event files
# (osf.io/5semf) to the OpenProcess Trace Standard 0.4.0-draft (Level 2 +
# Level 1 core tables). Base R only.
#
# Privacy: the source files contain `subject` codes (Exp 1 + 2), submission
# timestamps (Exp 1 unnamed column, Exp 2 `submitted`) and IP addresses
# (Exp 2 `ip`). None of these are written to the outputs.

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
dataset_dir <- if (length(file_arg) > 0) dirname(normalizePath(sub("^--file=", "", file_arg[1]))) else getwd()
project_dir <- dirname(dirname(dataset_dir))
raw_dir <- Sys.getenv("PACHUR2018_RAW", file.path(project_dir, "rawdata", "Pachur2018", "data"))
out_dir <- file.path(dataset_dir, "processed_data")
f1 <- file.path(raw_dir, "Experiment 1.csv")
f2 <- file.path(raw_dir, "Experiment 2.csv")
if (!all(file.exists(f1, f2))) {
  stop("Raw files not found in ", raw_dir, ". Download them from https://osf.io/5semf/ ",
       "(Data/) or set PACHUR2018_RAW.", call. = FALSE)
}
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

dataset_id <- "pachur2018_prospectattention"
modality <- "mouselabweb"
tool <- "MouselabWEB"
keep_cols <- c("id", "expname", "subject", "choice", "event", "roword", "colord",
               "boxname", "boxin", "boxtime", "counter", "task", "version", "trial",
               "type", "gambletype", "cond", "task_position")

read_exp <- function(path, exp_id) {
  r <- read.csv(path, stringsAsFactors = FALSE, check.names = FALSE, na.strings = c("", "NA"))
  r <- r[intersect(keep_cols, names(r))]          # drops ip, submitted and unnamed timestamp
  if (!"cond" %in% names(r)) r$cond <- NA_character_
  if (!"task_position" %in% names(r)) r$task_position <- NA_integer_
  r$experiment_id <- exp_id
  r$raw_row <- seq_len(nrow(r))
  r
}
raw <- rbind(read_exp(f1, "exp1"), read_exp(f2, "exp2"))
raw$raw_row <- seq_len(nrow(raw))

# ---- gamble problems -------------------------------------------------------
g1 <- read.csv(file.path(dataset_dir, "gamble_problems_exp1.csv"))  # Table A1 of the paper
g2 <- read.csv(file.path(raw_dir, "Experiment 2_gamble problem IDs.csv"), sep = ";", check.names = FALSE)
names(g2) <- c("task", "A_px", "A_x", "A_py", "A_y", "B_px", "B_x", "B_py", "B_y")
g1$experiment_id <- "exp1"; g2$experiment_id <- "exp2"
gambles <- rbind(g1[names(g2)], g2)

# ---- participants, sessions, trials -----------------------------------------
pkey <- unique(raw[c("experiment_id", "subject")])
pkey <- pkey[order(pkey$experiment_id, pkey$subject), ]
pkey$participant_id <- paste0(ifelse(pkey$experiment_id == "exp1", "E1P", "E2P"),
                              sprintf("%03d", ave(seq_len(nrow(pkey)), pkey$experiment_id, FUN = seq_along)))
raw <- merge(raw, pkey, by = c("experiment_id", "subject"), sort = FALSE)
raw <- raw[order(raw$raw_row), ]
raw$session_id <- sprintf("S%03d", raw$trial)  # Exp 1: two sessions ~3 weeks apart; Exp 2: one

# A trial = participant x session x gamble problem (a few DB ids are shared).
raw$trial_key <- paste(raw$participant_id, raw$session_id, raw$task, sep = "|")
tr <- raw[!duplicated(raw$trial_key), c("trial_key", "experiment_id", "participant_id", "session_id",
                                         "task", "id", "expname", "version", "roword", "colord",
                                         "gambletype", "cond", "task_position", "raw_row")]
# Presentation order: Exp 2 has task_position; Exp 1 uses the database id
# (insertion order) within participant-session.
tr$ord_key <- ifelse(tr$experiment_id == "exp2", tr$task_position, tr$id)
tr <- tr[order(tr$experiment_id, tr$participant_id, tr$session_id, tr$ord_key, tr$raw_row), ]
tr$trial_order <- ave(seq_len(nrow(tr)), tr$participant_id, tr$session_id, FUN = seq_along)
tr$trial_id <- sprintf("T%05d", seq_len(nrow(tr)))
raw <- merge(raw, tr[c("trial_key", "trial_id", "trial_order")], by = "trial_key", sort = FALSE)
raw <- raw[order(raw$raw_row), ]

# Choice: the trial-level `choice` column (SpielA/SpielB). Its last onclick
# always agrees; a few trials have no recorded click or two choice values.
chosen <- tapply(raw$choice, raw$trial_id, function(z) {
  u <- unique(z); if (length(u) == 1) substring(u, 6) else NA_character_ })
clicks <- raw[raw$event == "onclick", ]
last_click <- clicks[!duplicated(clicks$trial_id, fromLast = TRUE), ]
n_clicks <- table(factor(clicks$trial_id, levels = tr$trial_id))

# ---- AOI decode --------------------------------------------------------------
# a1/a2/a3/a4 = option A outcome x / probability of x / outcome y / probability
# of y (same for b). Verified against the outcome-sign column celltypeF.
box_map <- data.frame(
  source_aoi_id = c("a1", "a2", "a3", "a4", "b1", "b2", "b3", "b4", "bA", "bB"),
  option_id = c(rep("A", 4), rep("B", 4), "A", "B"),
  attribute_id = c(rep(c("outcome", "probability"), 4), NA, NA),
  cell_index = c(1L, 1L, 2L, 2L, 1L, 1L, 2L, 2L, NA, NA),
  aoi_role = c(rep("cell", 8), "choice_button", "choice_button"),
  value_col = c("A_x", "A_px", "A_y", "A_py", "B_x", "B_px", "B_y", "B_py", NA, NA),
  stringsAsFactors = FALSE
)
box_map$aoi_id <- ifelse(box_map$aoi_role == "cell",
                         paste(box_map$option_id, box_map$attribute_id, box_map$cell_index, sep = "."),
                         paste0(box_map$option_id, ".choice_button"))
box_map$aoi_label <- ifelse(box_map$aoi_role == "cell",
                            paste(box_map$option_id, box_map$attribute_id, box_map$cell_index),
                            paste("Option", box_map$option_id, "choice button"))

cell_value <- function(exp_id, task, value_col) {
  out <- rep(NA_real_, length(task))
  ok <- !is.na(value_col)
  idx <- match(paste(exp_id[ok], task[ok]), paste(gambles$experiment_id, gambles$task))
  out[ok] <- mapply(function(i, col) gambles[[col]][i], idx, value_col[ok])
  out
}

# ---- events --------------------------------------------------------------------
ev <- merge(raw, box_map, by.x = "boxname", by.y = "source_aoi_id", all.x = TRUE, sort = FALSE)
ev <- ev[order(ev$raw_row), ]
ev$source_aoi_id <- ev$boxname
is_cell <- ev$aoi_role %in% "cell"
is_btn <- ev$aoi_role %in% "choice_button"
ev$event_type_raw <- ev$event
ev$event_type <- ifelse(ev$event == "onclick", "choice",
                 ifelse(ev$event == "submit", "submit",
                 ifelse(ev$event == "mouseover", "cursor_enter_aoi",
                 ifelse(ev$event == "mouseout" & is_cell, "aoi_visit",
                 ifelse(ev$event == "mouseout" & is_btn, "cursor_hover", "other")))))
ev$onset_ms <- ev$boxin
ev$duration_ms <- ifelse(ev$event %in% c("mouseout", "submit"), ev$boxtime, NA_real_)
ev$offset_ms <- ev$onset_ms + ev$duration_ms
ev$value_numeric <- cell_value(ev$experiment_id, ev$task, ifelse(is_cell, ev$value_col, NA))
ev$value_raw <- ifelse(ev$event == "onclick", substring(ev$boxname, 2), NA_character_)
ev$quality_flag <- NA_character_
ev$quality_flag[ev$event == "submit"] <- "raw_submit_event_on_cell"
ev$quality_flag[ev$event == "mouseover"] <- "raw_mouseover_event"

ev <- ev[order(ev$trial_id, ev$onset_ms, ev$raw_row), ]
ev$event_index <- ave(seq_len(nrow(ev)), ev$trial_id, FUN = seq_along)
acq <- ev$event_type == "aoi_visit"
ev$is_reacquisition <- NA
ev$is_reacquisition[acq] <- ave(ev$aoi_id[acq], ev$trial_id[acq], ev$aoi_id[acq], FUN = seq_along) > 1
ev$transition_from_aoi_id <- NA_character_
ev$transition_to_aoi_id <- NA_character_
ev$transition_from_aoi_id[acq] <- ave(ev$aoi_id[acq], ev$trial_id[acq], FUN = function(z) c(NA, z[-length(z)]))
ev$transition_to_aoi_id[acq] <- ave(ev$aoi_id[acq], ev$trial_id[acq], FUN = function(z) c(z[-1], NA))

process_events <- data.frame(
  study_id = dataset_id, experiment_id = ev$experiment_id, participant_id = ev$participant_id,
  session_id = ev$session_id, trial_id = ev$trial_id, event_index = ev$event_index,
  source_modality = modality, source_tool = tool, event_type = ev$event_type,
  source_event = ev$event_type_raw, source_aoi_id = ev$source_aoi_id, aoi_id = ev$aoi_id,
  aoi_label = ev$aoi_label, aoi_role = ev$aoi_role, option_id = ev$option_id,
  attribute_id = ev$attribute_id, cell_index = ev$cell_index,
  onset_ms = ev$onset_ms, offset_ms = ev$offset_ms, duration_ms = ev$duration_ms,
  value_raw = ev$value_raw, value_numeric = ev$value_numeric,
  source_counter = ev$counter, is_reacquisition = ev$is_reacquisition,
  transition_from_aoi_id = ev$transition_from_aoi_id, transition_to_aoi_id = ev$transition_to_aoi_id,
  is_aoi_unmapped = is.na(ev$aoi_id), is_offset_imputed = FALSE,
  decode_provenance = "layout", quality_flag = ev$quality_flag,
  stringsAsFactors = FALSE
)

# ---- trials table ------------------------------------------------------------
tr <- tr[order(tr$trial_id), ]
gi <- match(paste(tr$experiment_id, tr$task), paste(gambles$experiment_id, gambles$task))
ev_A <- gambles$A_x[gi] * gambles$A_px[gi] + gambles$A_y[gi] * gambles$A_py[gi]
ev_B <- gambles$B_x[gi] * gambles$B_px[gi] + gambles$B_y[gi] * gambles$B_py[gi]
lc <- last_click[match(tr$trial_id, last_click$trial_id), ]
resp <- unname(chosen[tr$trial_id])
two_choices <- is.na(resp)
no_click <- as.integer(n_clicks[tr$trial_id]) == 0
invalid_reason <- ifelse(two_choices, "conflicting_choice_values", NA_character_)
cond_label <- c(base = "control", gain = "gain_attention", loss = "loss_attention")
trials <- data.frame(
  study_id = dataset_id, experiment_id = tr$experiment_id, participant_id = tr$participant_id,
  session_id = tr$session_id, trial_id = tr$trial_id, trial_order = tr$trial_order,
  phase_id = "test",
  condition = ifelse(tr$experiment_id == "exp2", unname(cond_label[tr$cond]), NA_character_),
  task_domain = "risky_choice", trial_type = "two_option_gamble",
  screen_id = paste(tr$experiment_id, tr$task, sep = "_"),
  display_order_code = paste(tr$version, tr$roword, tr$colord, sep = "|"),
  layout_orientation = ifelse(tr$version == "hor", "horizontal", "vertical"),
  row_order = tr$roword, column_order = tr$colord,
  problem_id = tr$task, gamble_domain = tr$gambletype,
  ev_A = ev_A, ev_B = ev_B,
  response = resp, choice_option_id = resp,
  rt = ifelse(no_click, NA_real_, lc$boxin), rt_source = ifelse(no_click, "no_click_recorded", "last_click_onset"),
  n_clicks = as.integer(n_clicks[tr$trial_id]),
  is_invalid_trial = two_choices, invalid_reason = invalid_reason,
  stringsAsFactors = FALSE
)
trials <- trials[order(trials$experiment_id, trials$participant_id, trials$session_id, trials$trial_order), ]

# ---- participants --------------------------------------------------------------
demo <- read.csv(file.path(raw_dir, "Experiment 1_Demographics&Numeracy.csv"), sep = ";",
                 stringsAsFactors = FALSE, check.names = FALSE)[1:4]
names(demo) <- c("subject_index", "age", "sex", "numeracy")
demo <- demo[!is.na(demo$subject_index), ]
# Demographics rows follow SubjectNo of session 1 (README: session 2 lists
# subjects in the same order). SubjectNo only exists in the Exp 1 file.
e1 <- read.csv(f1, stringsAsFactors = FALSE, check.names = FALSE)[c("subject", "trial", "SubjectNo")]
e1 <- unique(e1[e1$trial == 1, c("subject", "SubjectNo")])
e1 <- merge(e1, pkey[pkey$experiment_id == "exp1", ], by = "subject")
e1 <- merge(e1, demo, by.x = "SubjectNo", by.y = "subject_index", all.x = TRUE)

participants <- unique(trials[c("study_id", "experiment_id", "participant_id")])
nt <- aggregate(trial_id ~ participant_id, trials, length)
participants$n_trials <- nt$trial_id[match(participants$participant_id, nt$participant_id)]
participants$n_sessions <- as.integer(tapply(trials$session_id, trials$participant_id,
                                             function(z) length(unique(z)))[participants$participant_id])
participants$condition <- trials$condition[match(participants$participant_id, trials$participant_id)]
participants$age <- e1$age[match(participants$participant_id, e1$participant_id)]
participants$sex <- e1$sex[match(participants$participant_id, e1$participant_id)]
participants$numeracy_bnt <- e1$numeracy[match(participants$participant_id, e1$participant_id)]
participants$is_excluded_participant <- FALSE
participants$exclusion_reason <- NA_character_

# ---- other tables -----------------------------------------------------------
alternatives <- do.call(rbind, lapply(c("A", "B"), function(o) data.frame(
  study_id = dataset_id, experiment_id = tr$experiment_id, trial_id = tr$trial_id,
  option_id = o, option_label = paste("Option", o), option_role = "gamble",
  outcome_1 = gambles[[paste0(o, "_x")]][gi], probability_1 = gambles[[paste0(o, "_px")]][gi],
  outcome_2 = gambles[[paste0(o, "_y")]][gi], probability_2 = gambles[[paste0(o, "_py")]][gi],
  expected_value = if (o == "A") ev_A else ev_B, stringsAsFactors = FALSE)))
alternatives <- alternatives[order(alternatives$trial_id, alternatives$option_id), ]

attributes <- data.frame(
  study_id = dataset_id, experiment_id = rep(c("exp1", "exp2"), each = 2),
  attribute_id = c("outcome", "probability"), attribute_label = c("Outcome", "Probability"),
  attribute_role = c("outcome", "probability"), attribute_scale = c("money", "probability"),
  higher_is_better = c(TRUE, NA), stringsAsFactors = FALSE
)

screens <- unique(trials[c("study_id", "experiment_id", "trial_id", "screen_id", "display_order_code", "problem_id")])
aoi_registry <- merge(screens, box_map, by = NULL)
aoi_registry$cell_value <- cell_value(aoi_registry$experiment_id, aoi_registry$problem_id,
                                      aoi_registry$value_col)
aoi_registry <- aoi_registry[order(aoi_registry$trial_id, aoi_registry$source_aoi_id), c(
  "study_id", "experiment_id", "screen_id", "trial_id", "aoi_id", "aoi_label", "aoi_role",
  "source_aoi_id", "option_id", "attribute_id", "cell_index", "cell_value", "display_order_code")]

study_metadata <- data.frame(
  study_id = dataset_id, experiment_id = c("exp1", "exp2"), dataset_id = dataset_id,
  task_domain = "risky_choice",
  task_name = c("Two-option risky choice, 91 problems, two sessions",
                "Two-option mixed gambles, 51 problems, attention manipulation (auto-closing boxes)"),
  source_modality = modality, source_tool = tool, license = "TBD",
  citation = "Pachur, Schulte-Mecklenbeck, Murphy, and Hertwig (2018). Prospect theory reflects selective allocation of attention. Journal of Experimental Psychology: General, 147(2), 147-169.",
  preprocessing_notes = "Source subject codes, IP addresses and submission timestamps excluded. Exp 1 gamble values from Table A1 of the paper; Exp 2 from the OSF gamble ID file.",
  stringsAsFactors = FALSE
)

# ---- derived measures --------------------------------------------------------
ac <- process_events[process_events$event_type == "aoi_visit", ]
summ <- function(y) {
  y <- y[order(y$event_index), ]; n <- nrow(y)
  within <- if (n > 1) sum(y$option_id[-1] == y$option_id[-n]) else 0
  between <- if (n > 1) sum(y$attribute_id[-1] == y$attribute_id[-n] & y$option_id[-1] != y$option_id[-n]) else 0
  data.frame(
    n_acquisitions = n, n_unique_aois = length(unique(y$aoi_id)),
    total_dwell_ms = sum(y$duration_ms), mean_dwell_ms = mean(y$duration_ms),
    n_reacquisitions = sum(y$is_reacquisition), time_to_first_aoi_ms = min(y$onset_ms),
    last_aoi_id = y$aoi_id[n],
    outcome_visits = sum(y$attribute_id == "outcome"), probability_visits = sum(y$attribute_id == "probability"),
    outcome_dwell_ms = sum(y$duration_ms[y$attribute_id == "outcome"]),
    probability_dwell_ms = sum(y$duration_ms[y$attribute_id == "probability"]),
    gain_outcome_dwell_ms = sum(y$duration_ms[y$attribute_id == "outcome" & y$value_numeric >= 0]),
    loss_outcome_dwell_ms = sum(y$duration_ms[y$attribute_id == "outcome" & y$value_numeric < 0]),
    option_a_dwell_ms = sum(y$duration_ms[y$option_id == "A"]),
    option_b_dwell_ms = sum(y$duration_ms[y$option_id == "B"]),
    within_option_transitions = within, same_attribute_between_option_transitions = between,
    search_index_attribute_minus_option = if (within + between > 0) (between - within) / (within + between) else NA_real_,
    stringsAsFactors = FALSE)
}
dm <- do.call(rbind, lapply(split(ac, ac$trial_id), summ))
dm$trial_id <- row.names(dm); row.names(dm) <- NULL
derived_measures <- merge(trials[c("study_id", "experiment_id", "participant_id", "session_id", "trial_id")],
                          dm, by = "trial_id", all.x = TRUE, sort = FALSE)
derived_measures$aggregation_level <- "trial"
derived_measures <- derived_measures[order(derived_measures$trial_id), c(
  "study_id", "experiment_id", "participant_id", "session_id", "trial_id", "aggregation_level",
  setdiff(names(dm), "trial_id"))]

# ---- Level 1 core --------------------------------------------------------------
std_type <- c(aoi_visit = "aoi_visit", choice = "choice", submit = "response",
              cursor_hover = "cursor_hover", cursor_enter_aoi = "cursor_enter_aoi")
trace_events_core <- data.frame(
  dataset_id = dataset_id, participant_id = process_events$participant_id,
  session_id = process_events$session_id, trial_id = process_events$trial_id,
  event_index = process_events$event_index, source_modality = modality,
  event_type = unname(std_type[process_events$event_type]),
  onset_ms = process_events$onset_ms, duration_ms = process_events$duration_ms,
  offset_ms = process_events$offset_ms, aoi_id = process_events$aoi_id,
  aoi_label = process_events$source_aoi_id, option_id = process_events$option_id,
  attribute_id = process_events$attribute_id, decode_provenance = process_events$decode_provenance,
  value_raw = process_events$value_raw, value_numeric = process_events$value_numeric,
  quality_flag = process_events$quality_flag, stringsAsFactors = FALSE
)
cs <- trace_events_core[trace_events_core$event_type == "aoi_visit", ]
events_core <- data.frame(
  dataset_id = cs$dataset_id, participant_id = cs$participant_id, trial_id = cs$trial_id,
  event_index = cs$event_index, onset_ms = cs$onset_ms, duration_ms = cs$duration_ms,
  option_id = cs$option_id, attribute_id = cs$attribute_id, aoi_label = cs$aoi_label,
  modality = modality, quality_flag = cs$quality_flag, stringsAsFactors = FALSE
)
trials_core <- data.frame(
  dataset_id = dataset_id, participant_id = trials$participant_id, session_id = trials$session_id,
  trial_id = trials$trial_id, task_domain = trials$task_domain, trial_order = trials$trial_order,
  response = trials$response, rt_ms = trials$rt, is_invalid_trial = trials$is_invalid_trial,
  condition = trials$condition, choice_option_id = trials$choice_option_id,
  invalid_reason = trials$invalid_reason, stringsAsFactors = FALSE
)

# ---- checks ----------------------------------------------------------------------
o <- order(trace_events_core$trial_id, trace_events_core$event_index)
stopifnot(
  all(trace_events_core$trial_id %in% trials_core$trial_id),
  !any(is.na(trace_events_core$event_type)),
  all(tapply(trace_events_core$event_index[o], trace_events_core$trial_id[o], function(z) all(z == seq_along(z)))),
  all(tapply(trace_events_core$onset_ms[o], trace_events_core$trial_id[o], function(z) all(diff(z) >= 0))),
  !any(process_events$is_aoi_unmapped),
  !any(is.na(process_events$value_numeric[process_events$event_type == "aoi_visit"])),
  !any(c("subject", "ip", "submitted") %in% c(names(trials), names(participants), names(process_events)))
)

w <- function(x, f) write.csv(x, file.path(out_dir, f), row.names = FALSE, na = "")
# Event tables exceed GitHub's 100 MB file limit as plain CSV: write gzipped.
wgz <- function(x, f) {
  con <- gzfile(file.path(out_dir, paste0(f, ".gz")), "w")
  write.csv(x, con, row.names = FALSE, na = "")
  close(con)
}
w(study_metadata, "study_metadata.csv"); w(participants, "participants.csv"); w(trials, "trials.csv")
w(alternatives, "alternatives.csv"); w(attributes, "attributes.csv"); w(aoi_registry, "aoi_registry.csv")
wgz(process_events, "process_events.csv"); w(derived_measures, "derived_measures.csv")
wgz(trace_events_core, "trace_events_core.csv"); wgz(events_core, "events_core.csv"); w(trials_core, "trials_core.csv")

cat("Wrote ", dataset_id, " to ", out_dir, "\n", sep = "")
for (e in c("exp1", "exp2")) {
  cat(e, ": participants ", sum(participants$experiment_id == e), ", trials ", sum(trials$experiment_id == e),
      ", acquisitions ", sum(process_events$experiment_id == e & process_events$event_type == "aoi_visit"),
      ", invalid trials ", sum(trials$is_invalid_trial[trials$experiment_id == e]),
      ", no-click trials ", sum(trials$rt_source[trials$experiment_id == e] == "no_click_recorded"), "\n", sep = "")
}
print(table(process_events$event_type))
