#!/usr/bin/env Rscript

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
if (length(file_arg) > 0) {
  script_path <- normalizePath(sub("^--file=", "", file_arg[1]))
  dataset_dir <- dirname(script_path)
} else {
  dataset_dir <- getwd()
}
# dataset folder lives in <project>/processed_files/<dataset_id>/
project_dir <- dirname(dirname(dataset_dir))
# The raw file is private (IP addresses, timestamps) and is not in the public
# repo. Set JOHNSON2008_RAW to its location, e.g. the private backend's
# rawdata/Mouselab/Johnson2008/2options_base.csv.
raw_path <- Sys.getenv(
  "JOHNSON2008_RAW",
  file.path(project_dir, "rawdata", "Mouselab", "Johnson2008", "2options_base.csv")
)
out_dir <- file.path(dataset_dir, "processed_data")

if (!file.exists(raw_path)) {
  stop("Raw file not found: ", raw_path, " (set JOHNSON2008_RAW)", call. = FALSE)
}
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

study_id <- "johnson2008_processdata"
info_source_aois <- c("Wa1", "Pa1", "Wa2", "Pa2", "Wb1", "Pb1", "Wb2", "Pb2")
button_source_aois <- c("GambleA", "GambleB")

raw <- read.csv(
  raw_path,
  stringsAsFactors = FALSE,
  na.strings = c("", "NA"),
  colClasses = c(
    id = "integer",
    expname = "character",
    subject = "character",
    ip = "character",
    condnum = "character",
    choice = "character",
    submitted = "character",
    event = "character",
    name = "character",
    value = "character",
    time = "numeric",
    WPorder = "character"
  )
)
raw$raw_row <- seq_len(nrow(raw))

normalize_choice <- function(x) {
  out <- rep(NA_character_, length(x))
  out[grepl("A$", x)] <- "A"
  out[grepl("B$", x)] <- "B"
  out
}

map_info_aoi <- function(source_aoi_id) {
  m <- regexec("^([WP])([ab])([12])$", source_aoi_id)
  parts <- regmatches(source_aoi_id, m)
  res <- data.frame(
    source_aoi_id = source_aoi_id,
    option_id = NA_character_,
    attribute_id = NA_character_,
    cell_index = NA_integer_,
    aoi_id = source_aoi_id,
    aoi_label = source_aoi_id,
    aoi_role = "cell",
    stringsAsFactors = FALSE
  )
  ok <- lengths(parts) == 4
  if (any(ok)) {
    code <- vapply(parts[ok], `[`, character(1), 2)
    option <- toupper(vapply(parts[ok], `[`, character(1), 3))
    cell <- as.integer(vapply(parts[ok], `[`, character(1), 4))
    attr <- ifelse(code == "W", "outcome", "probability")
    res$option_id[ok] <- option
    res$attribute_id[ok] <- attr
    res$cell_index[ok] <- cell
    res$aoi_id[ok] <- paste(option, attr, cell, sep = ".")
    res$aoi_label[ok] <- paste(option, attr, cell, sep = " ")
  }
  res
}

map_button_aoi <- function(source_aoi_id) {
  option <- sub("^Gamble", "", source_aoi_id)
  data.frame(
    source_aoi_id = source_aoi_id,
    option_id = option,
    attribute_id = NA_character_,
    cell_index = NA_integer_,
    aoi_id = paste0(option, ".choice_button"),
    aoi_label = paste("Option", option, "choice button"),
    aoi_role = "choice_button",
    stringsAsFactors = FALSE
  )
}

participant_key <- paste(raw$expname, raw$subject, sep = "::")
participant_map <- data.frame(
  participant_key = sort(unique(participant_key)),
  participant_id = sprintf("P%03d", seq_along(sort(unique(participant_key)))),
  stringsAsFactors = FALSE
)
raw$participant_key <- participant_key
raw <- merge(raw, participant_map, by = "participant_key", all.x = TRUE, sort = FALSE)
raw <- raw[order(raw$raw_row), ]

trial_source <- raw[!duplicated(raw$id), c(
  "id", "expname", "participant_id", "choice", "submitted", "WPorder", "raw_row"
)]
trial_source$submitted_dt <- as.POSIXct(
  trial_source$submitted,
  format = "%m/%d/%Y %H:%M:%S",
  tz = "UTC"
)
trial_source <- trial_source[order(
  trial_source$participant_id,
  trial_source$submitted_dt,
  trial_source$raw_row,
  trial_source$id
), ]
trial_source$trial_order <- ave(
  trial_source$id,
  trial_source$participant_id,
  FUN = seq_along
)
trial_source <- trial_source[order(trial_source$id), ]
trial_source$trial_id <- sprintf("T%03d", seq_len(nrow(trial_source)))

raw <- merge(
  raw,
  trial_source[c("id", "trial_id", "trial_order")],
  by = "id",
  all.x = TRUE,
  sort = FALSE
)
raw <- raw[order(raw$raw_row), ]

study_metadata <- data.frame(
  study_id = study_id,
  experiment_id = sort(unique(raw$expname)),
  dataset_id = "johnson2008_processdata",
  task_domain = "risky_choice",
  task_name = "Two-option risky choice",
  source_modality = "mouselabweb",
  source_tool = "MouselabWEB",
  license = "TBD",
  citation = "Johnson, Schulte-Mecklenbeck, and Willemsen (2008). Process Models Deserve Process Data.",
  preprocessing_notes = "Raw ip, submitted timestamp, source subject, and condnum are excluded from processed outputs.",
  stringsAsFactors = FALSE
)

participants <- unique(raw[c("expname", "participant_id")])
participants <- participants[order(participants$participant_id), ]
n_trials <- aggregate(
  trial_id ~ participant_id,
  unique(raw[c("participant_id", "trial_id")]),
  length
)
names(n_trials)[2] <- "n_trials"
participants <- merge(participants, n_trials, by = "participant_id", all.x = TRUE, sort = FALSE)
participants <- data.frame(
  study_id = study_id,
  experiment_id = participants$expname,
  participant_id = participants$participant_id,
  session_id = "S001",
  n_trials = participants$n_trials,
  is_excluded_participant = FALSE,
  exclusion_reason = NA_character_,
  stringsAsFactors = FALSE
)

order_rows <- raw[raw$event == "order", c("trial_id", "name", "value")]
row_order <- order_rows[order_rows$name == "row", c("trial_id", "value")]
col_order <- order_rows[order_rows$name == "col", c("trial_id", "value")]
names(row_order)[2] <- "row_order"
names(col_order)[2] <- "column_order"

first_click <- aggregate(
  time ~ trial_id,
  raw[raw$event == "onclick", c("trial_id", "time")],
  min
)
names(first_click)[2] <- "first_click_ms"
n_clicks <- aggregate(
  event ~ trial_id,
  raw[raw$event == "onclick", c("trial_id", "event")],
  length
)
names(n_clicks)[2] <- "n_clicks"
first_submit <- aggregate(
  time ~ trial_id,
  raw[raw$event == "submit", c("trial_id", "time")],
  min
)
names(first_submit)[2] <- "first_submit_ms"
n_submit <- aggregate(
  event ~ trial_id,
  raw[raw$event == "submit", c("trial_id", "event")],
  length
)
names(n_submit)[2] <- "n_submit_events"

trials <- trial_source[c("id", "trial_id", "expname", "participant_id", "trial_order", "choice", "WPorder")]
names(trials)[names(trials) == "expname"] <- "experiment_id"
names(trials)[names(trials) == "choice"] <- "response"
names(trials)[names(trials) == "WPorder"] <- "display_order_code"
trials$choice_option_id <- normalize_choice(trials$response)
trials$study_id <- study_id
trials$session_id <- "S001"
trials$phase_id <- "test"
trials$condition <- NA_character_
trials$task_domain <- "risky_choice"
trials$trial_type <- "two_option_gamble"
trials$screen_id <- paste0(trials$experiment_id, "_", trials$display_order_code)

trials <- merge(trials, row_order, by = "trial_id", all.x = TRUE, sort = FALSE)
trials <- merge(trials, col_order, by = "trial_id", all.x = TRUE, sort = FALSE)
trials <- merge(trials, first_click, by = "trial_id", all.x = TRUE, sort = FALSE)
trials <- merge(trials, n_clicks, by = "trial_id", all.x = TRUE, sort = FALSE)
trials <- merge(trials, first_submit, by = "trial_id", all.x = TRUE, sort = FALSE)
trials <- merge(trials, n_submit, by = "trial_id", all.x = TRUE, sort = FALSE)
trials$rt <- ifelse(!is.na(trials$first_click_ms), trials$first_click_ms, trials$first_submit_ms)
trials$rt_source <- ifelse(!is.na(trials$first_click_ms), "first_click_ms", "first_submit_ms")
trials$is_invalid_trial <- FALSE
trials$invalid_reason <- NA_character_
trials$n_clicks[is.na(trials$n_clicks)] <- 0L
trials$n_submit_events[is.na(trials$n_submit_events)] <- 0L
trials <- trials[order(trials$participant_id, trials$trial_order), c(
  "study_id", "experiment_id", "participant_id", "session_id", "trial_id",
  "trial_order", "phase_id", "condition", "task_domain", "trial_type",
  "screen_id", "display_order_code", "row_order", "column_order", "response",
  "choice_option_id", "rt", "rt_source", "first_click_ms", "first_submit_ms",
  "n_clicks", "n_submit_events", "is_invalid_trial", "invalid_reason"
)]

alternatives <- expand.grid(
  trial_id = trials$trial_id,
  option_id = c("A", "B"),
  stringsAsFactors = FALSE
)
alternatives <- merge(
  alternatives,
  trials[c("trial_id", "study_id", "experiment_id")],
  by = "trial_id",
  all.x = TRUE,
  sort = FALSE
)
alternatives$option_label <- paste("Option", alternatives$option_id)
alternatives$option_role <- "gamble"
alternatives <- alternatives[c(
  "study_id", "experiment_id", "trial_id", "option_id", "option_label", "option_role"
)]

attributes <- unique(data.frame(
  study_id = study_id,
  experiment_id = rep(sort(unique(raw$expname)), each = 4),
  attribute_id = rep(c("outcome", "probability", "cell_1", "cell_2"), times = length(unique(raw$expname))),
  attribute_label = rep(c("Outcome", "Probability", "Cell 1", "Cell 2"), times = length(unique(raw$expname))),
  attribute_role = rep(c("outcome", "probability", "cell_index", "cell_index"), times = length(unique(raw$expname))),
  attribute_scale = rep(c("money", "probability", "enumeration", "enumeration"), times = length(unique(raw$expname))),
  higher_is_better = rep(c(TRUE, TRUE, NA, NA), times = length(unique(raw$expname))),
  stringsAsFactors = FALSE
))

info_map <- map_info_aoi(info_source_aois)
button_map <- map_button_aoi(button_source_aois)
aoi_map <- rbind(info_map, button_map)
aoi_registry <- merge(
  unique(trials[c("study_id", "experiment_id", "trial_id", "screen_id", "display_order_code")]),
  aoi_map,
  by = NULL
)
aoi_registry <- aoi_registry[order(aoi_registry$trial_id, aoi_registry$source_aoi_id), c(
  "study_id", "experiment_id", "screen_id", "trial_id", "aoi_id", "aoi_label",
  "aoi_role", "source_aoi_id", "option_id", "attribute_id", "cell_index",
  "display_order_code"
)]

make_visits <- function(df) {
  out <- list()
  idx <- 1L
  keys <- unique(paste(df$trial_id, df$name, sep = "\r"))
  for (key in keys) {
    parts <- strsplit(key, "\r", fixed = TRUE)[[1]]
    y <- df[df$trial_id == parts[1] & df$name == parts[2], ]
    y <- y[order(y$time, y$raw_row), ]
    opens <- y[y$event == "mouseover", ]
    closes <- y[y$event == "mouseout", ]
    used_close <- rep(FALSE, nrow(closes))
    for (i in seq_len(nrow(opens))) {
      candidates <- which(!used_close & closes$time >= opens$time[i])
      close_i <- if (length(candidates) > 0) candidates[1] else NA_integer_
      if (!is.na(close_i)) {
        used_close[close_i] <- TRUE
        offset <- closes$time[close_i]
        close_row <- closes$raw_row[close_i]
        imputed <- FALSE
      } else {
        offset <- NA_real_
        close_row <- NA_integer_
        imputed <- TRUE
      }
      out[[idx]] <- data.frame(
        trial_id = opens$trial_id[i],
        source_aoi_id = opens$name[i],
        onset_ms = opens$time[i],
        offset_ms = offset,
        duration_ms = offset - opens$time[i],
        value_raw = opens$value[i],
        open_raw_row = opens$raw_row[i],
        close_raw_row = close_row,
        is_offset_imputed = imputed,
        stringsAsFactors = FALSE
      )
      idx <- idx + 1L
    }
  }
  if (length(out) == 0) {
    return(data.frame())
  }
  do.call(rbind, out)
}

info_raw <- raw[raw$event %in% c("mouseover", "mouseout") & raw$name %in% info_source_aois, ]
visits <- make_visits(info_raw)
visits <- merge(visits, aoi_map, by = "source_aoi_id", all.x = TRUE, sort = FALSE)
visits <- merge(
  visits,
  trials[c("trial_id", "study_id", "experiment_id", "participant_id", "session_id")],
  by = "trial_id",
  all.x = TRUE,
  sort = FALSE
)
visits$source_modality <- "mouselabweb"
visits$source_tool <- "MouselabWEB"
visits$event_type <- "aoi_visit"
visits$is_aoi_unmapped <- is.na(visits$aoi_id)
visits$quality_flag <- ifelse(visits$is_offset_imputed, "missing_mouseout", NA_character_)
visits <- visits[order(visits$participant_id, visits$trial_id, visits$onset_ms, visits$open_raw_row), ]
visits$is_reacquisition <- ave(
  visits$aoi_id,
  visits$trial_id,
  visits$aoi_id,
  FUN = seq_along
) > 1
visits$transition_from_aoi_id <- ave(
  visits$aoi_id,
  visits$trial_id,
  FUN = function(z) c(NA_character_, z[-length(z)])
)
visits$transition_to_aoi_id <- ave(
  visits$aoi_id,
  visits$trial_id,
  FUN = function(z) c(z[-1], NA_character_)
)

clicks <- raw[raw$event == "onclick" & raw$name %in% button_source_aois, c(
  "trial_id", "participant_id", "expname", "name", "time", "value", "raw_row"
)]
if (nrow(clicks) > 0) {
  clicks$source_aoi_id <- clicks$name
  clicks <- merge(clicks, button_map, by = "source_aoi_id", all.x = TRUE, sort = FALSE)
  clicks$study_id <- study_id
  clicks$experiment_id <- clicks$expname
  clicks$session_id <- "S001"
  clicks$source_modality <- "mouselabweb"
  clicks$source_tool <- "MouselabWEB"
  clicks$event_type <- "choice_click"
  clicks$onset_ms <- clicks$time
  clicks$offset_ms <- clicks$time
  clicks$duration_ms <- 0
  clicks$value_raw <- clicks$value
  clicks$is_reacquisition <- NA
  clicks$transition_from_aoi_id <- NA_character_
  clicks$transition_to_aoi_id <- NA_character_
  clicks$is_aoi_unmapped <- FALSE
  clicks$is_offset_imputed <- FALSE
  clicks$quality_flag <- NA_character_
  clicks$open_raw_row <- clicks$raw_row
  clicks$close_raw_row <- clicks$raw_row
}

submit_events <- raw[raw$event == "submit", c("trial_id", "participant_id", "expname", "time", "value", "raw_row")]
if (nrow(submit_events) > 0) {
  submit_events$study_id <- study_id
  submit_events$experiment_id <- submit_events$expname
  submit_events$session_id <- "S001"
  submit_events$source_modality <- "mouselabweb"
  submit_events$source_tool <- "MouselabWEB"
  submit_events$event_type <- "submit"
  submit_events$source_aoi_id <- NA_character_
  submit_events$aoi_id <- NA_character_
  submit_events$aoi_label <- NA_character_
  submit_events$aoi_role <- NA_character_
  submit_events$option_id <- NA_character_
  submit_events$attribute_id <- NA_character_
  submit_events$cell_index <- NA_integer_
  submit_events$onset_ms <- submit_events$time
  submit_events$offset_ms <- submit_events$time
  submit_events$duration_ms <- 0
  submit_events$value_raw <- submit_events$value
  submit_events$is_reacquisition <- NA
  submit_events$transition_from_aoi_id <- NA_character_
  submit_events$transition_to_aoi_id <- NA_character_
  submit_events$is_aoi_unmapped <- NA
  submit_events$is_offset_imputed <- FALSE
  submit_events$quality_flag <- NA_character_
  submit_events$open_raw_row <- submit_events$raw_row
  submit_events$close_raw_row <- submit_events$raw_row
}

event_cols <- c(
  "study_id", "experiment_id", "participant_id", "session_id", "trial_id",
  "source_modality", "source_tool", "event_type", "source_aoi_id", "aoi_id",
  "aoi_label", "aoi_role", "option_id", "attribute_id", "cell_index",
  "onset_ms", "offset_ms", "duration_ms", "value_raw", "is_reacquisition",
  "transition_from_aoi_id", "transition_to_aoi_id", "is_aoi_unmapped",
  "is_offset_imputed", "quality_flag", "open_raw_row", "close_raw_row"
)
process_events <- visits[event_cols]
if (exists("clicks") && nrow(clicks) > 0) {
  process_events <- rbind(process_events, clicks[event_cols])
}
if (exists("submit_events") && nrow(submit_events) > 0) {
  process_events <- rbind(process_events, submit_events[event_cols])
}
process_events <- process_events[order(
  process_events$participant_id,
  process_events$trial_id,
  process_events$onset_ms,
  process_events$open_raw_row
), ]
process_events$event_index <- ave(
  process_events$trial_id,
  process_events$participant_id,
  process_events$trial_id,
  FUN = seq_along
)
process_events <- process_events[c(
  "study_id", "experiment_id", "participant_id", "session_id", "trial_id",
  "event_index", "source_modality", "source_tool", "event_type",
  "source_aoi_id", "aoi_id", "aoi_label", "aoi_role", "option_id",
  "attribute_id", "cell_index", "onset_ms", "offset_ms", "duration_ms",
  "value_raw", "is_reacquisition", "transition_from_aoi_id",
  "transition_to_aoi_id", "is_aoi_unmapped", "is_offset_imputed",
  "quality_flag"
)]

info_events <- process_events[process_events$event_type == "aoi_visit", ]
summarize_trial <- function(y) {
  y <- y[order(y$onset_ms, y$event_index), ]
  transitions <- if (nrow(y) > 1) {
    data.frame(
      from_option = y$option_id[-nrow(y)],
      to_option = y$option_id[-1],
      from_attr = y$attribute_id[-nrow(y)],
      to_attr = y$attribute_id[-1],
      stringsAsFactors = FALSE
    )
  } else {
    data.frame(from_option = character(), to_option = character(), from_attr = character(), to_attr = character())
  }
  within_option <- sum(transitions$from_option == transitions$to_option, na.rm = TRUE)
  same_attr_between_option <- sum(
    transitions$from_attr == transitions$to_attr &
      transitions$from_option != transitions$to_option,
    na.rm = TRUE
  )
  denom <- within_option + same_attr_between_option
  search_index <- if (denom > 0) {
    (same_attr_between_option - within_option) / denom
  } else {
    NA_real_
  }
  data.frame(
    n_acquisitions = nrow(y),
    n_unique_aois = length(unique(y$aoi_id)),
    total_dwell_ms = sum(y$duration_ms, na.rm = TRUE),
    mean_dwell_ms = if (nrow(y) > 0) mean(y$duration_ms, na.rm = TRUE) else NA_real_,
    n_reacquisitions = sum(y$is_reacquisition, na.rm = TRUE),
    time_to_first_aoi_ms = if (nrow(y) > 0) min(y$onset_ms, na.rm = TRUE) else NA_real_,
    last_aoi_id = if (nrow(y) > 0) y$aoi_id[nrow(y)] else NA_character_,
    outcome_visits = sum(y$attribute_id == "outcome", na.rm = TRUE),
    probability_visits = sum(y$attribute_id == "probability", na.rm = TRUE),
    outcome_dwell_ms = sum(y$duration_ms[y$attribute_id == "outcome"], na.rm = TRUE),
    probability_dwell_ms = sum(y$duration_ms[y$attribute_id == "probability"], na.rm = TRUE),
    option_a_dwell_ms = sum(y$duration_ms[y$option_id == "A"], na.rm = TRUE),
    option_b_dwell_ms = sum(y$duration_ms[y$option_id == "B"], na.rm = TRUE),
    within_option_transitions = within_option,
    same_attribute_between_option_transitions = same_attr_between_option,
    search_index_attribute_minus_option = search_index,
    stringsAsFactors = FALSE
  )
}

derived_list <- lapply(split(info_events, info_events$trial_id), summarize_trial)
derived_measures <- do.call(rbind, derived_list)
derived_measures$trial_id <- row.names(derived_measures)
row.names(derived_measures) <- NULL
derived_measures <- merge(
  trials[c("study_id", "experiment_id", "participant_id", "session_id", "trial_id")],
  derived_measures,
  by = "trial_id",
  all.x = TRUE,
  sort = FALSE
)
derived_measures$aggregation_level <- "trial"
derived_measures <- derived_measures[c(
  "study_id", "experiment_id", "participant_id", "session_id", "trial_id",
  "aggregation_level", setdiff(names(derived_measures), c(
    "study_id", "experiment_id", "participant_id", "session_id", "trial_id", "aggregation_level"
  ))
)]

# Level 1 broad trace core (Trace Standard 0.4.0-draft). Raw Level 2 event
# types map onto the standard taxonomy: choice_click -> choice, submit ->
# response; aoi_visit is the canonical acquisition event.
std_event_type <- c(
  aoi_visit = "aoi_visit",
  choice_click = "choice",
  submit = "response"
)
trace_events_core <- data.frame(
  dataset_id = "johnson2008_processdata",
  participant_id = process_events$participant_id,
  session_id = process_events$session_id,
  trial_id = process_events$trial_id,
  event_index = process_events$event_index,
  source_modality = process_events$source_modality,
  event_type = unname(std_event_type[process_events$event_type]),
  onset_ms = process_events$onset_ms,
  duration_ms = process_events$duration_ms,
  offset_ms = process_events$offset_ms,
  aoi_id = process_events$aoi_id,
  aoi_label = process_events$source_aoi_id,
  option_id = process_events$option_id,
  attribute_id = process_events$attribute_id,
  value_raw = process_events$value_raw,
  quality_flag = process_events$quality_flag,
  stringsAsFactors = FALSE
)

# Acquisition-only compatibility view (standard Section 8.3). event_index is
# inherited from trace_events_core, so gaps are expected and permitted.
core_source <- trace_events_core[trace_events_core$event_type == "aoi_visit", ]
events_core <- data.frame(
  dataset_id = core_source$dataset_id,
  participant_id = core_source$participant_id,
  trial_id = core_source$trial_id,
  event_index = core_source$event_index,
  onset_ms = core_source$onset_ms,
  duration_ms = core_source$duration_ms,
  option_id = core_source$option_id,
  attribute_id = core_source$attribute_id,
  aoi_label = core_source$aoi_label,
  modality = core_source$source_modality,
  quality_flag = core_source$quality_flag,
  stringsAsFactors = FALSE
)

trials_core <- data.frame(
  dataset_id = "johnson2008_processdata",
  participant_id = trials$participant_id,
  session_id = trials$session_id,
  trial_id = trials$trial_id,
  task_domain = trials$task_domain,
  trial_order = trials$trial_order,
  response = trials$response,
  rt_ms = trials$rt,
  is_invalid_trial = trials$is_invalid_trial,
  condition = trials$condition,
  choice_option_id = trials$choice_option_id,
  invalid_reason = trials$invalid_reason,
  stringsAsFactors = FALSE
)

write.csv(study_metadata, file.path(out_dir, "study_metadata.csv"), row.names = FALSE, na = "")
write.csv(participants, file.path(out_dir, "participants.csv"), row.names = FALSE, na = "")
write.csv(trials, file.path(out_dir, "trials.csv"), row.names = FALSE, na = "")
write.csv(alternatives, file.path(out_dir, "alternatives.csv"), row.names = FALSE, na = "")
write.csv(attributes, file.path(out_dir, "attributes.csv"), row.names = FALSE, na = "")
write.csv(aoi_registry, file.path(out_dir, "aoi_registry.csv"), row.names = FALSE, na = "")
write.csv(process_events, file.path(out_dir, "process_events.csv"), row.names = FALSE, na = "")
write.csv(derived_measures, file.path(out_dir, "derived_measures.csv"), row.names = FALSE, na = "")
write.csv(trace_events_core, file.path(out_dir, "trace_events_core.csv"), row.names = FALSE, na = "")
write.csv(events_core, file.path(out_dir, "events_core.csv"), row.names = FALSE, na = "")
write.csv(trials_core, file.path(out_dir, "trials_core.csv"), row.names = FALSE, na = "")

cat("Wrote standardized Johnson 2008 files to ", out_dir, "\n", sep = "")
cat("Trials: ", nrow(trials), "\n", sep = "")
cat("Participants: ", nrow(participants), "\n", sep = "")
cat("Process events: ", nrow(process_events), "\n", sep = "")
cat("Trace events core (Level 1): ", nrow(trace_events_core), "\n", sep = "")
cat("Acquisition view events_core: ", nrow(events_core), "\n", sep = "")
cat("Core trials (Level 1): ", nrow(trials_core), "\n", sep = "")
