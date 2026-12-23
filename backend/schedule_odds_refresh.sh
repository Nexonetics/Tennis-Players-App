#!/usr/bin/env bash
# Schedule the daily college basketball odds pull with Amazon EventBridge Scheduler.
# Every day at 8:45am US Eastern time the scheduler invokes the API Lambda directly with
# {"task": "refresh_college_basketball"} (handled by app/scheduled.py), which pulls odds
# and records and saves them to the database, like the "Fetch latest odds" button.
# Each run also pulls NBA, NFL when a game is within 30h, and each ATP/WTA tournament with odds
# (backend/app/scheduled.py):
# ~3 Odds API credits per league with games, of the 500/month free plan.
#
# Safe to re-run: it updates the role and schedule in place.
#
# Usage:  backend/schedule_odds_refresh.sh
# Needs:  aws CLI logged in with IAM (create role, put role policy, pass role) and
#         EventBridge Scheduler permissions, and the Lambda deployed with the
#         scheduled-task handler (backend/deploy_lambda.sh).
#
# Pause:  aws scheduler update-schedule ... --state DISABLED  (or delete-schedule)
set -euo pipefail

FUNCTION="${FUNCTION:-tennis-players-api}"
REGION="${REGION:-us-east-1}"
SCHEDULE="${SCHEDULE:-college-basketball-odds-daily}"
ROLE="${ROLE:-college-basketball-odds-scheduler}"
# 08:45 every day in TIMEZONE. The scheduler applies the time zone, so this stays 8:45am ET through DST.
CRON="${CRON:-cron(45 8 * * ? *)}"
TIMEZONE="${TIMEZONE:-America/New_York}"

FUNCTION_ARN=$(aws lambda get-function --region "$REGION" --function-name "$FUNCTION" \
  --query 'Configuration.FunctionArn' --output text)
ACCOUNT=$(echo "$FUNCTION_ARN" | cut -d: -f5)

# Role the scheduler assumes to invoke the function, limited to this account's schedules.
TRUST_POLICY=$(cat <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": {"Service": "scheduler.amazonaws.com"},
    "Action": "sts:AssumeRole",
    "Condition": {"StringEquals": {"aws:SourceAccount": "$ACCOUNT"}}
  }]
}
EOF
)
INVOKE_POLICY=$(cat <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "lambda:InvokeFunction",
    "Resource": ["$FUNCTION_ARN", "$FUNCTION_ARN:*"]
  }]
}
EOF
)

if ROLE_ARN=$(aws iam get-role --role-name "$ROLE" --query 'Role.Arn' --output text 2>/dev/null); then
  echo "Role $ROLE exists"
  aws iam update-assume-role-policy --role-name "$ROLE" --policy-document "$TRUST_POLICY"
else
  echo "Creating role $ROLE"
  ROLE_ARN=$(aws iam create-role --role-name "$ROLE" \
    --description "EventBridge Scheduler: invoke $FUNCTION for the daily college basketball odds pull" \
    --assume-role-policy-document "$TRUST_POLICY" --query 'Role.Arn' --output text)
  NEW_ROLE=1
fi
aws iam put-role-policy --role-name "$ROLE" --policy-name invoke-api-lambda --policy-document "$INVOKE_POLICY"
# A brand-new role takes a few seconds before the scheduler is allowed to use it.
if [ "${NEW_ROLE:-0}" = "1" ]; then sleep 15; fi

# Retries cover delivery problems only (throttling); a failed pull shows up in CloudWatch.
TARGET=$(cat <<EOF
{
  "Arn": "$FUNCTION_ARN",
  "RoleArn": "$ROLE_ARN",
  "Input": "{\"task\": \"refresh_college_basketball\"}",
  "RetryPolicy": {"MaximumRetryAttempts": 2, "MaximumEventAgeInSeconds": 3600}
}
EOF
)
ARGS=(
  --region "$REGION" --name "$SCHEDULE"
  --schedule-expression "$CRON" --schedule-expression-timezone "$TIMEZONE"
  --flexible-time-window Mode=OFF --state ENABLED --target "$TARGET"
  --description "Daily college basketball odds pull (backend/schedule_odds_refresh.sh)"
)
if aws scheduler get-schedule --region "$REGION" --name "$SCHEDULE" >/dev/null 2>&1; then
  echo "Updating schedule $SCHEDULE"
  aws scheduler update-schedule "${ARGS[@]}" >/dev/null
else
  echo "Creating schedule $SCHEDULE"
  aws scheduler create-schedule "${ARGS[@]}" >/dev/null
fi

aws scheduler get-schedule --region "$REGION" --name "$SCHEDULE" \
  --query '{Schedule:Name,State:State,When:ScheduleExpression,TimeZone:ScheduleExpressionTimezone}' --output table
echo "Logs: CloudWatch log group /aws/lambda/$FUNCTION (look for 'Scheduled task done')."
