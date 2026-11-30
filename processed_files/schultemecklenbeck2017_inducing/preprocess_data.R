#!/usr/bin/env Rscript
# Schulte-Mecklenbeck, Kuehberger, Gagl & Hutzler (2017), Inducing Thought
# Processes. Eye-tracking risky choice (free vs. instructed EV / PH strategy).
# Converts the AOI fixation file to the OpenProcess Trace Standard
# (0.4.0-draft): Level 1 core tables + Level 2 rich tables.
# Base R only.

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
if (length(file_arg) > 0) {
  dataset_dir <- dirname(normalizePath(sub("^--file=", "", file_arg[1])))
} else {
  dataset_dir <- getwd()
}
# dataset folder lives in <project>/processed_files/<dataset_id>/
project_dir <- dirname(dirname(dataset_dir))
raw_path <- Sys.getenv(
  "SM2017_RAW",
  file.path(project_dir, "rawdata", "SchulteMecklenbeck2017", "data", "0_rawdata.csv")
)
out_dir <- file.path(dataset_dir, "processed_data")
if (!file.exists(raw_path)) {
  stop("Raw file not found: ", raw_path,
       "\nGet it from https://github.com/michaelschulte/InducingCognitiveProcesses (data/0_rawdata.csv)",
       " or set SM2017_RAW.", call. = FALSE)
}
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

dataset_id <- "schultemecklenbeck2017_inducing"
experiment_id <- "inducing_thought_processes"
modality <- "eye_tracking"
tool <- "EyeLink CL"

raw <- read.csv(raw_path, stringsAsFactors = FALSE, na.strings = c("", "NA"))
raw$raw_row <- seq_len(nrow(raw))

# Participant 23's second block was recorded under vp 25 (fix documented in the
# original 1_DataCleaning.R). vp 25's own data are in the vertical layout (q),
# the misfiled block is in the horizontal layout (h).
raw$vp[raw$vp == 25 & raw$orientation == "h"] <- 23
raw$participant_id <- sprintf("P%03d", raw$vp)

# ---- trials ---------------------------------------------------------------
raw$trial_key <- paste(raw$vp, raw$condition, raw$gamble, sep = "|")
trial_rows <- raw[!duplicated(raw$trial_key), ]
trial_rows <- trial_rows[order(trial_rows$raw_row), ]
# Per the paper, every participant did the FREE block first and the
# instructed (EV or PH) block second; 24 problems in randomized order within
# each block. In the source file 15 participants have their instructed block
# first, so file order is not reliable across blocks. trial_order follows the
# paper's design (FREE = 1-24, instructed = 25-48), keeping file order within
# a block; the raw file order is kept as source_file_order.
trial_rows$source_file_order <- ave(trial_rows$raw_row, trial_rows$participant_id, FUN = seq_along)
trial_rows$block <- ifelse(trial_rows$condition == "FREE", 1L, 2L)
trial_rows <- trial_rows[order(trial_rows$participant_id, trial_rows$block, trial_rows$raw_row), ]
trial_rows$trial_order <- ave(trial_rows$raw_row, trial_rows$participant_id, FUN = seq_along)
trial_rows <- trial_rows[order(trial_rows$raw_row), ]
trial_rows$trial_id <- sprintf("T%04d", seq_len(nrow(trial_rows)))
raw <- merge(raw, trial_rows[c("trial_key", "trial_id", "trial_order")], by = "trial_key", sort = FALSE)
raw <- raw[order(raw$raw_row), ]

# Block (first/second condition) per participant, in presentation order.
# Order in which the two conditions appear in the source file (see above).
block_tab <- unique(raw[c("participant_id", "condition")])
file_cond_order <- tapply(block_tab$condition, block_tab$participant_id, paste, collapse = "_then_")
instructed <- tapply(raw$condition, raw$participant_id, function(z) setdiff(unique(z), "FREE")[1])

# Gamble number -> task number of the paper's appendix (from 1_DataCleaning.R).
appendix_task <- c(7, 10, 11, 14, 18, 19, 5, 9, 13, 16, 17, 24,
                   1, 6, 12, 15, 20, 23, 2, 3, 4, 8, 21, 22)
loss_tasks <- c(6, 11, 17, 5, 7, 12, 9, 8, 10, 18, 23, 24)

# Decode the stimulus code. Pair k (label_k, value_k) of the underscore-split
# stimcode is the cell shown at screen position k (verified: 100% of
# fixations match on label). Positions 1-4 = first gamble (s1 -> option A),
# 5-8 = second gamble (s2 -> option B). Outcome/probability cells come in
# adjacent position pairs (1,2), (3,4), (5,6), (7,8) = branches. Source AOI
# labels are NOT reliable for branch identity (some codes repeat a label), so
# the decode is positional.
decode_stim <- function(code) {
  x <- strsplit(code, "_", fixed = TRUE)[[1]]
  lab <- x[seq(1, 15, 2)]
  val <- as.numeric(x[seq(2, 16, 2)])
  pos <- 1:8
  data.frame(
    screen_position = pos,
    source_aoi_id = lab,
    option_id = ifelse(pos <= 4, "A", "B"),
    attribute_id = ifelse(substr(lab, 1, 1) == "g", "outcome", "probability"),
    cell_index = ((pos - 1) %/% 2) %% 2 + 1,
    cell_value = val,
    stringsAsFactors = FALSE
  )
}
stim_codes <- unique(raw$stimcode)
stim_map <- do.call(rbind, lapply(stim_codes, function(s) cbind(stimcode = s, decode_stim(s))))
stim_map$aoi_id <- paste(stim_map$option_id, stim_map$attribute_id, stim_map$cell_index, sep = ".")
stim_map$aoi_label <- paste(stim_map$option_id, stim_map$attribute_id, stim_map$cell_index)

# Gamble summaries per stimcode (for alternatives + EV).
gamble_summary <- function(s) {
  m <- stim_map[stim_map$stimcode == s, ]
  res <- lapply(c("A", "B"), function(o) {
    y <- m[m$option_id == o, ]
    out <- y$cell_value[y$attribute_id == "outcome"][order(y$cell_index[y$attribute_id == "outcome"])]
    pr <- y$cell_value[y$attribute_id == "probability"][order(y$cell_index[y$attribute_id == "probability"])]
    data.frame(stimcode = s, option_id = o,
               outcome_1 = out[1], probability_1 = pr[1],
               outcome_2 = out[2], probability_2 = pr[2],
               expected_value = sum(out * pr), stringsAsFactors = FALSE)
  })
  do.call(rbind, res)
}
gambles <- do.call(rbind, lapply(stim_codes, gamble_summary))
stopifnot(all(abs(gambles$probability_1 + gambles$probability_2 - 1) < 1e-9))

# ---- events (fixations) ----------------------------------------------------
raw$screen_position <- as.integer(sub("pos", "", raw$position))
ev <- merge(raw, stim_map, by = c("stimcode", "screen_position"), all.x = TRUE, sort = FALSE,
            suffixes = c("", ".map"))
ev <- ev[order(ev$raw_row), ]
stopifnot(nrow(ev) == nrow(raw), all(ev$AOI == ev$source_aoi_id))
value_mismatch <- abs(ev$RealValue - ev$cell_value) > 1e-9

# The raw file has fixation durations and order but no timestamps. Onsets are
# reconstructed as cumulative AOI fixation time; saccades and fixations
# outside the 8 AOIs are not in the file, so onset_ms is a lower bound on the
# true elapsed time.
ev$offset_ms <- ave(ev$fixtime, ev$trial_id, FUN = cumsum)
ev$onset_ms <- ev$offset_ms - ev$fixtime
ev$duration_ms <- ev$fixtime
ev$is_reacquisition <- ave(ev$aoi_id, ev$trial_id, ev$aoi_id, FUN = seq_along) > 1
prev <- function(z) c(NA_character_, z[-length(z)])
nxt <- function(z) c(z[-1], NA_character_)
ev$transition_from_aoi_id <- ave(ev$aoi_id, ev$trial_id, FUN = prev)
ev$transition_to_aoi_id <- ave(ev$aoi_id, ev$trial_id, FUN = nxt)
ev$quality_flag <- ifelse(value_mismatch, "onset_reconstructed;value_differs_from_stimcode",
                          "onset_reconstructed")

trial_end <- aggregate(offset_ms ~ trial_id, ev, max)
names(trial_end)[2] <- "total_fixation_ms"

fix_events <- data.frame(
  study_id = dataset_id, experiment_id = experiment_id,
  participant_id = ev$participant_id, session_id = "S001", trial_id = ev$trial_id,
  source_modality = modality, source_tool = tool, event_type = "aoi_fixation",
  source_aoi_id = ev$source_aoi_id, aoi_id = ev$aoi_id, aoi_label = ev$aoi_label,
  aoi_role = "cell", option_id = ev$option_id, attribute_id = ev$attribute_id,
  cell_index = ev$cell_index, screen_position = ev$screen_position,
  onset_ms = ev$onset_ms, offset_ms = ev$offset_ms, duration_ms = ev$duration_ms,
  value_raw = ev$RealValue, value_numeric = ev$cell_value,
  fixation_in_run = ev$nfixAOI, source_ph_relation = ev$PHrelations,
  is_reacquisition = ev$is_reacquisition,
  transition_from_aoi_id = ev$transition_from_aoi_id,
  transition_to_aoi_id = ev$transition_to_aoi_id,
  is_aoi_unmapped = is.na(ev$aoi_id), is_offset_imputed = FALSE,
  is_onset_imputed = TRUE, decode_provenance = "layout",
  quality_flag = ev$quality_flag, sort_key = ev$nfixGesamt,
  stringsAsFactors = FALSE
)

# One choice event per trial (the response is stored on the last fixation row).
ch <- ev[!is.na(ev$choice), ]
ch <- merge(ch[c("trial_id", "participant_id", "choice")], trial_end, by = "trial_id")
choice_events <- data.frame(
  study_id = dataset_id, experiment_id = experiment_id,
  participant_id = ch$participant_id, session_id = "S001", trial_id = ch$trial_id,
  source_modality = modality, source_tool = tool, event_type = "choice",
  source_aoi_id = NA_character_, aoi_id = NA_character_, aoi_label = NA_character_,
  aoi_role = NA_character_, option_id = ch$choice, attribute_id = NA_character_,
  cell_index = NA_integer_, screen_position = NA_integer_,
  onset_ms = ch$total_fixation_ms, offset_ms = NA_real_, duration_ms = NA_real_,
  value_raw = ch$choice, value_numeric = NA_real_,
  fixation_in_run = NA_integer_, source_ph_relation = NA_character_,
  is_reacquisition = NA, transition_from_aoi_id = NA_character_,
  transition_to_aoi_id = NA_character_, is_aoi_unmapped = NA,
  is_offset_imputed = FALSE, is_onset_imputed = TRUE,
  decode_provenance = "layout", quality_flag = "onset_is_end_of_last_fixation",
  sort_key = 1e9, stringsAsFactors = FALSE
)

process_events <- rbind(fix_events, choice_events)
process_events <- process_events[order(process_events$participant_id, process_events$trial_id,
                                       process_events$sort_key), ]
process_events$event_index <- ave(seq_len(nrow(process_events)), process_events$trial_id,
                                  FUN = seq_along)
process_events$sort_key <- NULL
first_cols <- c("study_id", "experiment_id", "participant_id", "session_id", "trial_id", "event_index")
process_events <- process_events[c(first_cols, setdiff(names(process_events), first_cols))]

# ---- trials table ----------------------------------------------------------
tr <- trial_rows
tr <- merge(tr, ch[c("trial_id", "choice")], by = "trial_id", suffixes = c(".x", ""), sort = FALSE)
tr <- merge(tr, trial_end, by = "trial_id", sort = FALSE)
gA <- gambles[gambles$option_id == "A", c("stimcode", "expected_value")]
gB <- gambles[gambles$option_id == "B", c("stimcode", "expected_value")]
names(gA)[2] <- "ev_A"; names(gB)[2] <- "ev_B"
tr <- merge(tr, gA, by = "stimcode", sort = FALSE)
tr <- merge(tr, gB, by = "stimcode", sort = FALSE)
tr$problem_number <- as.integer(sub("g", "", tr$gamble))
tr$appendix_task_id <- appendix_task[tr$problem_number]
tr <- tr[order(tr$participant_id, tr$trial_order), ]

trials <- data.frame(
  study_id = dataset_id, experiment_id = experiment_id,
  participant_id = tr$participant_id, session_id = "S001", trial_id = tr$trial_id,
  trial_order = tr$trial_order, phase_id = paste0("block", tr$block),
  source_file_order = tr$source_file_order,
  condition = tr$condition, task_domain = "risky_choice",
  trial_type = "two_option_gamble", screen_id = tr$stimcode,
  display_order_code = paste(tr$list, tr$orientation, sep = "_"),
  layout_orientation = ifelse(tr$orientation == "h", "horizontal", "vertical"),
  counterbalancing_list = tr$list,
  problem_id = paste0("g", tr$problem_number), appendix_task_id = tr$appendix_task_id,
  gamble_domain = ifelse(tr$appendix_task_id %in% loss_tasks, "loss", "gain"),
  ph_reasons = ifelse(tr$appendix_task_id <= 12, 1L, ifelse(tr$appendix_task_id <= 18, 2L, 3L)),
  ev_A = tr$ev_A, ev_B = tr$ev_B,
  response = tr$choice, choice_option_id = tr$choice,
  rt = NA_real_, rt_source = "not_recorded",
  total_fixation_ms = tr$total_fixation_ms,
  n_fixations = as.integer(table(ev$trial_id)[tr$trial_id]),
  is_invalid_trial = FALSE, invalid_reason = NA_character_,
  stringsAsFactors = FALSE
)

participants <- data.frame(
  study_id = dataset_id, experiment_id = experiment_id,
  participant_id = sort(unique(trials$participant_id)), session_id = "S001",
  stringsAsFactors = FALSE
)
participants$n_trials <- as.integer(table(trials$participant_id)[participants$participant_id])
participants$instructed_condition <- unname(instructed[participants$participant_id])
participants$source_file_condition_order <- unname(file_cond_order[participants$participant_id])
participants$layout_orientation <- trials$layout_orientation[match(participants$participant_id, trials$participant_id)]
participants$counterbalancing_list <- trials$counterbalancing_list[match(participants$participant_id, trials$participant_id)]
participants$is_excluded_participant <- FALSE
participants$exclusion_reason <- NA_character_

alternatives <- merge(trials[c("study_id", "experiment_id", "trial_id", "screen_id")],
                      gambles, by.x = "screen_id", by.y = "stimcode", sort = FALSE)
alternatives$option_label <- paste("Option", alternatives$option_id)
alternatives$option_role <- "gamble"
alternatives <- alternatives[order(alternatives$trial_id, alternatives$option_id), c(
  "study_id", "experiment_id", "trial_id", "option_id", "option_label", "option_role",
  "outcome_1", "probability_1", "outcome_2", "probability_2", "expected_value")]

attributes <- data.frame(
  study_id = dataset_id, experiment_id = experiment_id,
  attribute_id = c("outcome", "probability"), attribute_label = c("Outcome", "Probability"),
  attribute_role = c("outcome", "probability"), attribute_scale = c("money", "probability"),
  higher_is_better = c(TRUE, NA), stringsAsFactors = FALSE
)

aoi_registry <- merge(trials[c("study_id", "experiment_id", "trial_id", "screen_id", "display_order_code")],
                      stim_map, by.x = "screen_id", by.y = "stimcode", sort = FALSE)
aoi_registry$aoi_role <- "cell"
aoi_registry <- aoi_registry[order(aoi_registry$trial_id, aoi_registry$screen_position), c(
  "study_id", "experiment_id", "screen_id", "trial_id", "aoi_id", "aoi_label", "aoi_role",
  "source_aoi_id", "option_id", "attribute_id", "cell_index", "screen_position",
  "cell_value", "display_order_code")]

study_metadata <- data.frame(
  study_id = dataset_id, experiment_id = experiment_id, dataset_id = dataset_id,
  task_domain = "risky_choice", task_name = "Two-option risky choice, free vs. instructed EV/PH",
  source_modality = modality, source_tool = tool, license = "TBD",
  citation = "Schulte-Mecklenbeck, Kuehberger, Gagl, and Hutzler (2017). Inducing Thought Processes. Journal of Behavioral Decision Making, 30(5), 1001-1013.",
  preprocessing_notes = paste(
    "AOI cells decoded from screen position via stimcode (source AOI labels kept but unreliable for branch).",
    "Option A = first gamble (positions 1-4) = Gamble A of the paper's Table A1.",
    "No timestamps in source: onsets are cumulative AOI fixation time (lower bound).",
    "vp 25 horizontal-layout block reassigned to vp 23 as in original cleaning script.",
    "Block order from the paper (FREE first); source file order kept as source_file_order."),
  stringsAsFactors = FALSE
)

# ---- derived measures (dwell level: consecutive fixations on one AOI) -------
fx <- process_events[process_events$event_type == "aoi_fixation", ]
summarize_trial <- function(y) {
  y <- y[order(y$event_index), ]
  run <- cumsum(c(TRUE, y$aoi_id[-1] != y$aoi_id[-nrow(y)]))
  d <- data.frame(aoi_id = tapply(y$aoi_id, run, `[`, 1),
                  option_id = tapply(y$option_id, run, `[`, 1),
                  attribute_id = tapply(y$attribute_id, run, `[`, 1),
                  dur = tapply(y$duration_ms, run, sum), stringsAsFactors = FALSE)
  n <- nrow(d)
  within <- if (n > 1) sum(d$option_id[-1] == d$option_id[-n]) else 0
  between <- if (n > 1) sum(d$attribute_id[-1] == d$attribute_id[-n] & d$option_id[-1] != d$option_id[-n]) else 0
  data.frame(
    n_fixations = nrow(y), n_dwells = n, n_unique_aois = length(unique(d$aoi_id)),
    total_fixation_ms = sum(y$duration_ms), mean_fixation_ms = mean(y$duration_ms),
    mean_dwell_ms = mean(d$dur), n_redwells = n - length(unique(d$aoi_id)),
    last_aoi_id = d$aoi_id[n],
    outcome_fixations = sum(y$attribute_id == "outcome"),
    probability_fixations = sum(y$attribute_id == "probability"),
    outcome_dwell_ms = sum(y$duration_ms[y$attribute_id == "outcome"]),
    probability_dwell_ms = sum(y$duration_ms[y$attribute_id == "probability"]),
    option_a_dwell_ms = sum(y$duration_ms[y$option_id == "A"]),
    option_b_dwell_ms = sum(y$duration_ms[y$option_id == "B"]),
    within_option_transitions = within,
    same_attribute_between_option_transitions = between,
    search_index_attribute_minus_option = if (within + between > 0) (between - within) / (within + between) else NA_real_,
    stringsAsFactors = FALSE
  )
}
dm <- do.call(rbind, lapply(split(fx, fx$trial_id), summarize_trial))
dm$trial_id <- row.names(dm); row.names(dm) <- NULL
derived_measures <- merge(trials[c("study_id", "experiment_id", "participant_id", "session_id", "trial_id")],
                          dm, by = "trial_id", sort = FALSE)
derived_measures$aggregation_level <- "trial"
derived_measures <- derived_measures[order(derived_measures$participant_id, derived_measures$trial_id), c(
  "study_id", "experiment_id", "participant_id", "session_id", "trial_id", "aggregation_level",
  setdiff(names(dm), "trial_id"))]

# ---- Level 1 core ----------------------------------------------------------
trace_events_core <- data.frame(
  dataset_id = dataset_id, participant_id = process_events$participant_id,
  session_id = process_events$session_id, trial_id = process_events$trial_id,
  event_index = process_events$event_index, source_modality = modality,
  event_type = process_events$event_type, onset_ms = process_events$onset_ms,
  duration_ms = process_events$duration_ms, offset_ms = process_events$offset_ms,
  aoi_id = process_events$aoi_id, aoi_label = process_events$source_aoi_id,
  option_id = process_events$option_id, attribute_id = process_events$attribute_id,
  decode_provenance = process_events$decode_provenance,
  value_raw = process_events$value_raw, value_numeric = process_events$value_numeric,
  quality_flag = process_events$quality_flag, stringsAsFactors = FALSE
)
cs <- trace_events_core[trace_events_core$event_type == "aoi_fixation", ]
events_core <- data.frame(
  dataset_id = cs$dataset_id, participant_id = cs$participant_id, trial_id = cs$trial_id,
  event_index = cs$event_index, onset_ms = cs$onset_ms, duration_ms = cs$duration_ms,
  option_id = cs$option_id, attribute_id = cs$attribute_id, aoi_label = cs$aoi_label,
  modality = modality, quality_flag = cs$quality_flag, stringsAsFactors = FALSE
)
trials_core <- data.frame(
  dataset_id = dataset_id, participant_id = trials$participant_id,
  session_id = trials$session_id, trial_id = trials$trial_id,
  task_domain = trials$task_domain, trial_order = trials$trial_order,
  response = trials$response, rt_ms = trials$rt, is_invalid_trial = trials$is_invalid_trial,
  condition = trials$condition, choice_option_id = trials$choice_option_id,
  invalid_reason = trials$invalid_reason, stringsAsFactors = FALSE
)

# ---- checks ----------------------------------------------------------------
stopifnot(
  all(trace_events_core$trial_id %in% trials_core$trial_id),
  all(tapply(trace_events_core$event_index, trace_events_core$trial_id,
             function(z) all(sort(z) == seq_along(z)))),
  all(tapply(trace_events_core$onset_ms[order(trace_events_core$trial_id, trace_events_core$event_index)],
             trace_events_core$trial_id[order(trace_events_core$trial_id, trace_events_core$event_index)],
             function(z) all(diff(z) >= 0))),
  all(!is.na(trials$choice_option_id)),
  !any(fix_events$is_aoi_unmapped)
)

w <- function(x, f) write.csv(x, file.path(out_dir, f), row.names = FALSE, na = "")
w(study_metadata, "study_metadata.csv"); w(participants, "participants.csv")
w(trials, "trials.csv"); w(alternatives, "alternatives.csv"); w(attributes, "attributes.csv")
w(aoi_registry, "aoi_registry.csv"); w(process_events, "process_events.csv")
w(derived_measures, "derived_measures.csv"); w(trace_events_core, "trace_events_core.csv")
w(events_core, "events_core.csv"); w(trials_core, "trials_core.csv")

cat("Wrote ", dataset_id, " to ", out_dir, "\n", sep = "")
cat("Participants: ", nrow(participants), "  Trials: ", nrow(trials),
    "  Fixations: ", nrow(fix_events), "  Choice events: ", nrow(choice_events), "\n", sep = "")
cat("Fixations whose RealValue differs from stimcode value: ", sum(value_mismatch), "\n", sep = "")
