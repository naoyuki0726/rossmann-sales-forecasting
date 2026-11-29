# Rossmann Store 1: shared preprocessing and evaluation helpers.
# Run all scripts from the repository root in RStudio or via Rscript.
# Data are NOT committed to this repository (Kaggle competition rules).

PROJECT_DIR <- normalizePath(Sys.getenv("ROSSMANN_PROJECT_DIR", unset = "."),
                             mustWork = TRUE)
DATA_PATH <- Sys.getenv("ROSSMANN_TRAIN_CSV",
                        unset = file.path(PROJECT_DIR, "data", "train.csv"))
OUTPUT_DIR <- file.path(PROJECT_DIR, "results")
dir.create(OUTPUT_DIR, recursive = TRUE, showWarnings = FALSE)

if (!file.exists(DATA_PATH)) {
  stop("train.csv not found: ", DATA_PATH,
       "\nDownload it from Kaggle and place it at data/train.csv, or set ROSSMANN_TRAIN_CSV.")
}

raw <- utils::read.csv(DATA_PATH, stringsAsFactors = FALSE)
required <- c("Store", "Open", "Date", "Sales", "Customers", "Promo",
              "DayOfWeek", "SchoolHoliday")
missing_columns <- setdiff(required, names(raw))
if (length(missing_columns)) {
  stop("Missing required columns: ", paste(missing_columns, collapse = ", "))
}
raw$Date <- as.Date(raw$Date, format = "%Y-%m-%d")
if (anyNA(raw$Date)) stop("Date column contains invalid dates")

# Keep only open days at Store 1, removing zero-sales observations.
# This also means that predictions are for the next OPEN days, not all calendar days.
store1 <- subset(raw, Store == 1 & Open == 1 & Sales > 0)
store1 <- store1[order(store1$Date), , drop = FALSE]
if (anyDuplicated(store1$Date)) stop("Duplicate dates for Store 1")
if (anyNA(store1[, required])) stop("Missing values found in required fields")

# Monday is the reference category. Sunday is not represented by a dummy;
# stop rather than silently conflate an open Sunday with Monday.
if (any(store1$DayOfWeek == 7)) {
  stop("Open Sundays exist; add a dow_7 indicator and recheck the weekday baseline")
}
for (d in 2:6) {
  store1[[paste0("dow_", d)]] <- as.integer(store1$DayOfWeek == d)
}

train <- subset(store1, Date >= as.Date("2013-01-02") &
                        Date <= as.Date("2015-06-30"))
test <- subset(store1, Date >= as.Date("2015-07-01") &
                       Date <= as.Date("2015-07-31"))
if (nrow(train) < 100 || nrow(test) < 1) {
  stop("Insufficient training or test rows; verify the original train.csv")
}

ENDOG <- c("Sales", "Customers")
EXOG_PROMO <- "Promo"
EXOG_WEEKDAY <- paste0("dow_", 2:6)
EXOG_BOTH <- c(EXOG_PROMO, EXOG_WEEKDAY)
EXOG_SCHOOL <- "SchoolHoliday"
EXOG_ALL <- c(EXOG_BOTH, EXOG_SCHOOL)

rmse <- function(actual, forecast) {
  if (length(actual) != length(forecast) || !length(actual) ||
      any(!is.finite(actual)) || any(!is.finite(forecast))) {
    stop("Invalid input to RMSE")
  }
  sqrt(mean((actual - forecast)^2))
}

make_forecast_table <- function(model_name, pred) {
  pred <- as.matrix(pred)
  if (nrow(pred) != nrow(test) || ncol(pred) != length(ENDOG)) {
    stop("Incorrect forecast matrix shape for ", model_name)
  }
  data.frame(Date = test$Date, Model = model_name,
             Actual_Sales = test$Sales, Forecast_Sales = pred[, 1],
             Actual_Customers = test$Customers, Forecast_Customers = pred[, 2])
}

score_forecast <- function(tbl, lag, scaling = "none") {
  data.frame(Model = tbl$Model[1], Lag = lag, Scaling = scaling,
             Sales_RMSE = rmse(tbl$Actual_Sales, tbl$Forecast_Sales),
             Customers_RMSE = rmse(tbl$Actual_Customers, tbl$Forecast_Customers))
}

cat("Store 1 / open days: training", nrow(train),
    "rows; evaluation", nrow(test), "rows\n")
cat("Training:", as.character(min(train$Date)), "to",
    as.character(max(train$Date)), "\n")
cat("Evaluation:", as.character(min(test$Date)), "to",
    as.character(max(test$Date)), "\n")
