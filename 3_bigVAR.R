# BigVAR (VARX-L): recursive forecasts and training-only feature scaling.
# This script runs a configurable selection of lag/scaling experiments.
source("1_preprocessing.R", encoding = "UTF-8")
if (!requireNamespace("BigVAR", quietly = TRUE)) {
  stop("Install the BigVAR package: install.packages('BigVAR')")
}

P <- as.integer(Sys.getenv("BIGVAR_LAG", unset = "21"))
if (is.na(P) || P < 1 || P >= nrow(train) / 3) stop("Invalid BIGVAR_LAG")
USE_SCHOOL <- identical(Sys.getenv("BIGVAR_USE_SCHOOL_HOLIDAY", "0"), "1")
EXOG <- if (USE_SCHOOL) EXOG_ALL else EXOG_BOTH
SUFFIX <- paste0("p", P, if (USE_SCHOOL) "_school" else "")

# Examples: BIGVAR_SCALINGS=none,endog_z,all_z (default)
#           BIGVAR_SCALINGS=none,endog_z,all_z,endog_iqr,all_iqr,
#                           endog_mad,all_mad,endog_minmax,all_minmax
scaling_requested <- strsplit(Sys.getenv("BIGVAR_SCALINGS", "none,endog_z,all_z"),
                              ",", fixed = TRUE)[[1]]
SCALINGS <- unique(trimws(scaling_requested))
valid_scalings <- c("none", "endog_z", "all_z", "endog_iqr", "all_iqr",
                    "endog_mad", "all_mad", "endog_minmax", "all_minmax")
if (!length(SCALINGS) || any(!SCALINGS %in% valid_scalings)) {
  stop("Invalid BIGVAR_SCALINGS. Allowed: ", paste(valid_scalings, collapse = ", "))
}

# Return values and future exogenous variables standardized using TRAINING data
# only. In case an IQR/MAD is zero (common for binary indicators), leave the
# affected column unchanged rather than dividing by zero.
prepare_scaled <- function(scaling, endog, exog) {
  columns <- c(endog, exog)
  train_matrix <- as.matrix(train[, columns, drop = FALSE])
  future_matrix <- as.matrix(test[, exog, drop = FALSE])
  storage.mode(train_matrix) <- "double"
  storage.mode(future_matrix) <- "double"
  centers <- setNames(rep(0, length(columns)), columns)
  spreads <- setNames(rep(1, length(columns)), columns)

  if (scaling != "none") {
    selected <- if (startsWith(scaling, "endog_")) endog else columns
    method <- sub("^(endog|all)_", "", scaling)
    for (col in selected) {
      values <- train_matrix[, col]
      if (method == "z") {
        location <- mean(values)
        scale_value <- stats::sd(values)
      } else if (method == "iqr") {
        location <- stats::median(values)
        scale_value <- stats::IQR(values)
      } else if (method == "mad") {
        location <- stats::median(values)
        scale_value <- stats::mad(values, constant = 1)
      } else if (method == "minmax") {
        location <- min(values)
        scale_value <- max(values) - min(values)
      } else {
        stop("Unsupported scaling method: ", method)
      }
      if (!is.finite(scale_value) || scale_value <= 0) {
        message("Zero spread for ", col, " under ", method,
                "; keeping original values")
        location <- 0
        scale_value <- 1
      }
      centers[[col]] <- location
      spreads[[col]] <- scale_value
      train_matrix[, col] <- (values - location) / scale_value
      if (col %in% exog) {
        future_matrix[, col] <- (future_matrix[, col] - location) / scale_value
      }
    }
  }
  list(train_matrix = train_matrix, future_matrix = future_matrix,
       center = centers, spread = spreads)
}

# Recursive multi-step VARX forecasts.
# With k endogenous series, p lags, and m contemporaneous exogenous series,
# betaPred has k rows and (1 + k*p + m) columns in this BigVAR setup.
# Regressors are: [intercept, y_(t-1), ..., y_(t-p), x_t].
# Build these values explicitly to avoid constructing an extra row when using
# VARXLagCons on an artificially appended future-response placeholder.
recursive_bigvar <- function(beta, y_train, x_train, x_future, p) {
  beta <- as.matrix(beta)
  history_y <- as.matrix(y_train)
  x_future <- as.matrix(x_future)
  k <- ncol(history_y)
  m <- ncol(x_future)
  expected_features <- 1L + k * p + m
  if (nrow(beta) != k || ncol(beta) != expected_features) {
    stop("Unexpected BigVAR coefficient dimensions: beta is ",
         nrow(beta), "x", ncol(beta), "; expected ", k,
         "x", expected_features, " for p=", p, ".")
  }
  if (nrow(history_y) < p) stop("Insufficient endogenous history")
  predictions <- matrix(NA_real_, nrow(x_future), k,
                        dimnames = list(NULL, colnames(y_train)))
  for (h in seq_len(nrow(x_future))) {
    # Lag 1 first, lag p last; retain Sales/Customers column order within lag.
    lagged <- unlist(lapply(seq_len(p), function(j) {
      as.numeric(history_y[nrow(history_y) - j + 1L, ])
    }), use.names = FALSE)
    regressors <- c(1, lagged, as.numeric(x_future[h, ]))
    stopifnot(length(regressors) == ncol(beta))
    one_step <- as.numeric(beta %*% regressors)
    if (any(!is.finite(one_step))) stop("Non-finite forecast at step ", h)
    predictions[h, ] <- one_step
    history_y <- rbind(history_y, one_step)
  }
  predictions
}

all_predictions <- list()
all_scores <- list()
all_coefficients <- list()

for (scaling in SCALINGS) {
  name <- paste0("BigVAR_", scaling, "_", SUFFIX)
  cat("Running", name, "\n")
  scaled <- prepare_scaled(scaling, ENDOG, EXOG)
  fit <- BigVAR::constructModel(
    Y = scaled$train_matrix,
    p = P, struct = "Basic", gran = c(50, 10), h = 1,
    cv = "Rolling", VARX = list(k = length(ENDOG), s = 0, contemp = TRUE),
    verbose = FALSE, IC = TRUE
  )
  result <- BigVAR::cv.BigVAR(fit)
  beta <- as.matrix(result@betaPred)
  pred_scaled <- recursive_bigvar(beta,
      scaled$train_matrix[, ENDOG, drop = FALSE],
      scaled$train_matrix[, EXOG, drop = FALSE],
      scaled$future_matrix, P)
  # Inverse scaling for predicted endogenous variables (no test targets used).
  pred <- sweep(sweep(pred_scaled, 2, scaled$spread[ENDOG], "*"),
                2, scaled$center[ENDOG], "+")

  prediction_table <- make_forecast_table(name, pred)
  all_predictions[[name]] <- prediction_table
  all_scores[[name]] <- score_forecast(prediction_table, P, scaling)
  all_coefficients[[name]] <- data.frame(
    Model = name,
    Equation = rep(ENDOG, each = ncol(beta)),
    Coefficient_Index = rep(seq_len(ncol(beta)), times = nrow(beta)),
    Estimate = as.vector(t(beta)),
    Is_Zero = as.vector(t(beta == 0))
  )
  print(all_scores[[name]])
}

predictions_df <- do.call(rbind, all_predictions)
scores_df <- do.call(rbind, all_scores)
coefficients_df <- do.call(rbind, all_coefficients)
rownames(predictions_df) <- NULL
rownames(scores_df) <- NULL
rownames(coefficients_df) <- NULL
utils::write.csv(predictions_df,
                 file.path(OUTPUT_DIR, paste0("predictions_bigvar_", SUFFIX, ".csv")),
                 row.names = FALSE)
utils::write.csv(scores_df,
                 file.path(OUTPUT_DIR, paste0("rmse_bigvar_", SUFFIX, ".csv")),
                 row.names = FALSE)
utils::write.csv(coefficients_df,
                 file.path(OUTPUT_DIR, paste0("coefficients_bigvar_", SUFFIX, ".csv")),
                 row.names = FALSE)
cat("Saved BigVAR forecasts, scores and coefficients in results/\n")
