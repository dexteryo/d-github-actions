#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 3 ]; then
  echo "usage: env-power.sh <schedule-group> <start|stop> <wait>" >&2
  exit 2
fi

group=$1
action=$2
wait_for_targets=$3

if ! [[ "$group" =~ ^[0-9A-Za-z_.-]{1,64}$ ]]; then
  echo "schedule-group must be 1 to 64 letters, digits, hyphens, underscores or dots: $group" >&2
  exit 2
fi

case "$action" in
  start | stop) ;;
  *)
    echo "action must be start or stop: $action" >&2
    exit 2
    ;;
esac

case "$wait_for_targets" in
  true | false) ;;
  *)
    echo "wait must be true or false: $wait_for_targets" >&2
    exit 2
    ;;
esac

names=$(aws scheduler list-schedules --group-name "$group" --query 'Schedules[].Name' --output text)
mapfile -t schedules < <(printf '%s\n' "$names" | tr '\t' '\n' | sed -e '/^$/d' -e '/^None$/d' | sort)

targets_of() {
  local kind=$1 name
  for name in "${schedules[@]}"; do
    case "$name" in
      "$group-$action-$kind-"*)
        aws scheduler get-schedule --group-name "$group" --name "$name" --query 'Target.Input' --output text
        ;;
    esac
  done
}

database_inputs=$(targets_of db)
service_inputs=$(targets_of svc)
# Command substitution drops errexit, and without it a schedule that cannot be read would be skipped.
instance_ids=$(set -e; targets_of ec2 | jq -r '.InstanceIds[]')
mapfile -t databases < <(printf '%s\n' "$database_inputs" | sed '/^$/d' | jq -r '.DbInstanceIdentifier')
mapfile -t services < <(printf '%s\n' "$service_inputs" | sed '/^$/d' | jq -r '[.Cluster, .Service, (.DesiredCount | tostring)] | @tsv')
mapfile -t instances < <(printf '%s\n' "$instance_ids" | sed '/^$/d')

if [ "${#databases[@]}" -eq 0 ] && [ "${#services[@]}" -eq 0 ] && [ "${#instances[@]}" -eq 0 ]; then
  echo "no $action schedules found in schedule group $group" >&2
  exit 1
fi

database_status() {
  aws rds describe-db-instances --db-instance-identifier "$1" --query 'DBInstances[0].DBInstanceStatus' --output text
}

instance_state() {
  aws ec2 describe-instances --instance-ids "$1" --query 'Reservations[0].Instances[0].State.Name' --output text
}

pending_databases=()
pending_instances=()

check_databases() {
  local identifier status verb=started
  [ "$action" = start ] || verb=stopped
  for identifier in "${databases[@]}"; do
    status=$(database_status "$identifier")
    case "$action:$status" in
      start:stopped | stop:available) pending_databases+=("$identifier") ;;
      start:available | start:starting | stop:stopped | stop:stopping) echo "database $identifier is already $status" ;;
      *)
        echo "database $identifier is $status and cannot be $verb now; nothing was changed" >&2
        exit 1
        ;;
    esac
  done
}

check_instances() {
  local instance state verb=started
  [ "$action" = start ] || verb=stopped
  for instance in "${instances[@]}"; do
    state=$(instance_state "$instance")
    case "$action:$state" in
      start:stopped | stop:running) pending_instances+=("$instance") ;;
      start:running | start:pending | stop:stopped | stop:stopping) echo "instance $instance is already $state" ;;
      *)
        echo "instance $instance is $state and cannot be $verb now; nothing was changed" >&2
        exit 1
        ;;
    esac
  done
}

start_databases() {
  local identifier
  for identifier in "${pending_databases[@]}"; do
    echo "starting database $identifier"
    aws rds start-db-instance --db-instance-identifier "$identifier" > /dev/null
  done
}

start_instances() {
  local instance
  for instance in "${pending_instances[@]}"; do
    echo "starting instance $instance"
    aws ec2 start-instances --instance-ids "$instance" > /dev/null
  done
}

wait_for_instances() {
  local instance
  if [ "$wait_for_targets" = true ]; then
    for instance in "${instances[@]}"; do
      echo "waiting for instance $instance"
      if ! aws ec2 wait instance-running --instance-ids "$instance"; then
        echo "instance $instance is not running; its state and state reason:" >&2
        aws ec2 describe-instances --instance-ids "$instance" --query 'Reservations[0].Instances[0].[State.Name, StateReason.Message]' --output text >&2
        exit 1
      fi
    done
  fi
}

wait_for_databases() {
  local identifier
  if [ "$wait_for_targets" = true ]; then
    for identifier in "${databases[@]}"; do
      echo "waiting for database $identifier"
      aws rds wait db-instance-available --db-instance-identifier "$identifier"
    done
  fi
}

stop_databases() {
  local identifier
  for identifier in "${pending_databases[@]}"; do
    echo "stopping database $identifier"
    aws rds stop-db-instance --db-instance-identifier "$identifier" > /dev/null
  done
}

stop_instances() {
  local instance
  for instance in "${pending_instances[@]}"; do
    echo "stopping instance $instance"
    aws ec2 stop-instances --instance-ids "$instance" > /dev/null
  done
}

scale_services() {
  local cluster service count
  for line in "${services[@]}"; do
    IFS=$'\t' read -r cluster service count <<< "$line"
    echo "setting $service in $cluster to $count tasks"
    aws ecs update-service --cluster "$cluster" --service "$service" --desired-count "$count" --query 'service.serviceName' --output text > /dev/null
  done
  if [ "$wait_for_targets" = true ]; then
    for line in "${services[@]}"; do
      IFS=$'\t' read -r cluster service count <<< "$line"
      echo "waiting for $service to settle"
      aws ecs wait services-stable --cluster "$cluster" --services "$service"
    done
  fi
}

[ "${#databases[@]}" -eq 0 ] || check_databases
[ "${#instances[@]}" -eq 0 ] || check_instances

if [ "$action" = start ]; then
  [ "${#databases[@]}" -eq 0 ] || start_databases
  [ "${#instances[@]}" -eq 0 ] || start_instances
  [ "${#instances[@]}" -eq 0 ] || wait_for_instances
  [ "${#databases[@]}" -eq 0 ] || wait_for_databases
  [ "${#services[@]}" -eq 0 ] || scale_services
else
  [ "${#services[@]}" -eq 0 ] || scale_services
  [ "${#pending_databases[@]}" -eq 0 ] || stop_databases
  [ "${#pending_instances[@]}" -eq 0 ] || stop_instances
fi

echo "$group: $action done"
