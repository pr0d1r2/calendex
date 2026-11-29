#!/usr/bin/env bash
# A local Spark Connect server for engine 4 (analytics §I, C2): Spark
# 4.1.1 from the dev shell's PySpark jars (analytics B1: the 4.0.1 server
# of pkgs.spark refused the Go client's requests), bound to 127.0.0.1 on
# a free port, its pid, logs and scratch under one state directory.
#
# usage: analytics/connect.sh start          prints sc://127.0.0.1:PORT
#        analytics/connect.sh stop
#        analytics/connect.sh run CMD [ARG...]  start, CMD with SPARK_REMOTE
#                                               set, stop; exits as CMD
#
# env: ANALYTICS_STATE (default $CALENDEX_ROOT/.data/analytics or the
#      repo's .data/analytics), ANALYTICS_SPARK_HOME (default: the
#      installed pyspark package), SPARK_DRIVER_MEMORY (4g),
#      SPARK_SHUFFLE_PARTITIONS (16), ANALYTICS_CONNECT_TIMEOUT (120 s).
set -euo pipefail

usage() {
  echo 'usage: analytics/connect.sh start|stop|run CMD [ARG...]' >&2
  exit 2
}

[ "$#" -ge 1 ] || usage

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
state=${ANALYTICS_STATE:-${CALENDEX_ROOT:-$here/..}/.data/analytics}/connect
class=org.apache.spark.sql.connect.service.SparkConnectServer

spark_home() {
  if [ -n "${ANALYTICS_SPARK_HOME:-}" ]; then
    echo "$ANALYTICS_SPARK_HOME"
  else
    python3 -c 'import os, pyspark; print(os.path.dirname(pyspark.__file__))'
  fi
}

# Spark's daemon script keys its pid file on these; one state directory
# per checkout keeps parallel worktrees apart.
daemon() {
  SPARK_HOME=$(spark_home) SPARK_PID_DIR=$state SPARK_LOG_DIR=$state \
    SPARK_IDENT_STRING=calendex SPARK_LOCAL_IP=127.0.0.1 \
    "$(spark_home)/sbin/spark-daemon.sh" "$@"
}

free_port() {
  python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'
}

pid_of() {
  local f
  for f in "$state"/*"$class"-1.pid; do
    [ -f "$f" ] && cat "$f" && return 0
  done
  return 1
}

start() {
  mkdir -p "$state"
  local port pid waited=0 timeout=${ANALYTICS_CONNECT_TIMEOUT:-120}
  port=$(free_port)
  daemon submit "$class" 1 --name 'Spark Connect server' \
    --driver-memory "${SPARK_DRIVER_MEMORY:-4g}" \
    --conf spark.connect.grpc.binding.address=127.0.0.1 \
    --conf "spark.connect.grpc.binding.port=$port" \
    --conf spark.sql.session.timeZone=UTC \
    --conf spark.ui.enabled=false \
    --conf "spark.sql.shuffle.partitions=${SPARK_SHUFFLE_PARTITIONS:-16}" \
    --conf "spark.local.dir=$state/local" \
    --conf "spark.sql.warehouse.dir=$state/warehouse" \
    --conf "spark.driver.extraJavaOptions=-Dderby.system.home=$state/derby" >&2
  pid=$(pid_of) || {
    echo "connect: no pid file in $state" >&2
    return 1
  }
  until (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; do
    if ! kill -0 "$pid" 2>/dev/null || [ "$waited" -ge "$timeout" ]; then
      echo "connect: server did not listen on $port within ${waited}s; log:" >&2
      tail -n 20 "$state"/*.out >&2 || true
      stop
      return 1
    fi
    sleep 1
    waited=$((waited + 1))
  done
  echo "$port" >"$state/port"
  echo "sc://127.0.0.1:$port"
}

# Spark's own stop sends TERM and returns; this waits for the JVM to
# exit and KILLs it after ANALYTICS_STOP_TIMEOUT seconds (default 30).
stop() {
  local pid waited=0
  if ! pid=$(pid_of); then
    echo 'connect: not running' >&2
    return 0
  fi
  daemon stop "$class" 1 >&2 || true
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$waited" -ge "${ANALYTICS_STOP_TIMEOUT:-30}" ]; then
      kill -KILL "$pid" 2>/dev/null || true
      break
    fi
    sleep 1
    waited=$((waited + 1))
  done
  rm -f "$state"/*"$class"-1.pid "$state/port"
}

case "$1" in
  start)
    [ "$#" -eq 1 ] || usage
    start
    ;;
  stop)
    [ "$#" -eq 1 ] || usage
    stop
    ;;
  run)
    shift
    [ "$#" -ge 1 ] || usage
    # The trap goes first: an interrupt while the JVM boots still stops
    # it (analytics B4).
    trap stop EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    remote=$(start)
    status=0
    SPARK_REMOTE=$remote "$@" || status=$?
    exit "$status"
    ;;
  *) usage ;;
esac
