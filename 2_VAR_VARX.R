# VAR / VARX: AIC-based lag selection and recursive multi-step forecasting.
source("1_preprocessing.R", encoding = "UTF-8")
if (!requireNamespace("vars", quietly = TRUE)) {
  stop("Install the vars package: install.packages('vars')")
}

model_exog <- list(
  VAR = character(0),
  VARX_Promo = EXOG_PROMO,
  VARX_Weekday = EXOG_WEEKDAY,
  VARX_Promo_Weekday = EXOG_BOTH
)
# Optional additional sensitivity analysis, not used in the core four-way comparison.
if (Sys.getenv("INCLUDE_SCHOOL_HOLIDAY", "0") == "1") {
  model_exog$VARX_Promo_Weekday_School <- EXOG_ALL
}

forecast_tables <- list()
score_tables <- list()
model_fits <- list()

for (name in names(model_exog)) {
  features <- model_exog[[name]]
  x_train <- if (length(features)) as.matrix(train[, features, drop = FALSE]) else NULL
  x_test <- if (length(features)) as.matrix(test[, features, drop = FALSE]) else NULL

  selected <- vars::VARselect(train[, ENDOG, drop = FALSE], lag.max = 14,
                              type = "const", exogen = x_train)
  lag_order <- as.integer(selected$selection["AIC(n)"])
  if (is.na(lag_order) || lag_order < 1) stop("Invalid AIC lag for ", name)

  fitted <- vars::VAR(train[, ENDOG, drop = FALSE], p = lag_order,
                      type = "const", exogen = x_train)
  # Only scheduled/observed exogenous test features are supplied. No test Sales or
  # Customers are used as lagged inputs during the evaluation horizon.
  predicted <- stats::predict(fitted, n.ahead = nrow(test), dumvar = x_test)
  values <- cbind(Sales = predicted$fcst$Sales[, "fcst"],
                  Customers = predicted$fcst$Customers[, "fcst"])

  forecast_tables[[name]] <- make_forecast_table(name, values)
  score_tables[[name]] <- score_forecast(forecast_tables[[name]], lag_order)
  model_fits[[name]] <- fitted
  cat(name, "| lag:", lag_order,
      "| Sales RMSE:", round(score_tables[[name]]$Sales_RMSE, 2),
      "| Customers RMSE:", round(score_tables[[name]]$Customers_RMSE, 2), "\n")
}

all_predictions <- do.call(rbind, forecast_tables)
all_scores <- do.call(rbind, score_tables)
rownames(all_predictions) <- NULL
rownames(all_scores) <- NULL
utils::write.csv(all_predictions, file.path(OUTPUT_DIR, "predictions_var.csv"),
                 row.names = FALSE)
utils::write.csv(all_scores, file.path(OUTPUT_DIR, "rmse_var.csv"),
                 row.names = FALSE)
saveRDS(model_fits, file.path(OUTPUT_DIR, "var_models.rds"))
cat("Saved VAR/VARX predictions and RMSE to results/\n")
