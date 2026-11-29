#!/usr/bin/env bats
# Mirror of analytics/connect.sh (analytics:T3, paradigm/V30). A stub
# Spark home stands in for PySpark's: its spark-daemon.sh starts a small
# listener on the requested port and keeps Spark's pid-file layout.

setup() {
  script="$BATS_TEST_DIRNAME/../../../analytics/connect.sh"
  export ANALYTICS_STATE="$BATS_TEST_TMPDIR/state"
  export ANALYTICS_SPARK_HOME="$BATS_TEST_TMPDIR/spark"
  export ANALYTICS_CONNECT_TIMEOUT=10
  export CALLS="$BATS_TEST_TMPDIR/calls"
  mkdir -p "$ANALYTICS_SPARK_HOME/sbin"
  : >"$CALLS"
  cat >"$ANALYTICS_SPARK_HOME/sbin/spark-daemon.sh" <<'STUB'
#!/usr/bin/env bash
echo "$* SPARK_HOME=$SPARK_HOME SPARK_LOCAL_IP=$SPARK_LOCAL_IP" >>"$CALLS"
verb=$1 class=$2
pidfile="$SPARK_PID_DIR/spark-$SPARK_IDENT_STRING-$class-1.pid"
case "$verb" in
  submit)
    port=$(printf '%s\n' "$@" | sed -n 's/^spark.connect.grpc.binding.port=//p')
    echo "server log line" >"$SPARK_LOG_DIR/spark-$class-1.out"
    if [ -n "${STUB_DEAF:-}" ]; then
      sleep 60 &
    elif [ -n "${STUB_STUBBORN:-}" ]; then
      python3 -c 'import signal, socket, sys, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); s = socket.socket(); s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(); time.sleep(60)' "$port" &
    else
      python3 -c 'import socket, sys, time; s = socket.socket(); s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(); time.sleep(60)' "$port" &
    fi
    echo "$!" >"$pidfile"
    ;;
  stop)
    kill "$(cat "$pidfile")" 2>/dev/null
    ;;
esac
STUB
  chmod +x "$ANALYTICS_SPARK_HOME/sbin/spark-daemon.sh"
}

teardown() {
  local f
  for f in "$ANALYTICS_STATE"/connect/*.pid; do
    [ -f "$f" ] && kill -KILL "$(cat "$f")" 2>/dev/null
  done
  true
}

@test "no verb or an unknown one is refused with usage" {
  run bash "$script"
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
  run bash "$script" restart
  [ "$status" -eq 2 ]
  run bash "$script" run
  [ "$status" -eq 2 ]
}

@test "start prints the remote of a server bound to localhost, stop ends it" {
  run bash "$script" start
  [ "$status" -eq 0 ]
  remote=${lines[-1]}
  [[ "$remote" =~ ^sc://127\.0\.0\.1:[0-9]+$ ]]
  [ "$(cat "$ANALYTICS_STATE/connect/port")" = "${remote##*:}" ]
  grep -q 'spark.connect.grpc.binding.address=127.0.0.1' "$CALLS"
  grep -q 'spark.sql.session.timeZone=UTC' "$CALLS"
  grep -q "SPARK_HOME=$ANALYTICS_SPARK_HOME SPARK_LOCAL_IP=127.0.0.1" "$CALLS"
  pid=$(cat "$ANALYTICS_STATE"/connect/*.pid)
  run bash "$script" stop
  [ "$status" -eq 0 ]
  ! kill -0 "$pid" 2>/dev/null
  ! ls "$ANALYTICS_STATE"/connect/*.pid 2>/dev/null
  [ ! -f "$ANALYTICS_STATE/connect/port" ]
}

@test "stop with no server says so and succeeds" {
  run bash "$script" stop
  [ "$status" -eq 0 ]
  [[ "$output" == *"not running"* ]]
}

@test "run gives the command SPARK_REMOTE, keeps its status and stops the server" {
  run bash "$script" run bash -c 'echo "remote=$SPARK_REMOTE"; exit 3'
  [ "$status" -eq 3 ]
  [[ "$output" == *"remote=sc://127.0.0.1:"* ]]
  grep -q '^stop ' "$CALLS"
  ! ls "$ANALYTICS_STATE"/connect/*.pid 2>/dev/null
}

@test "a server that never listens fails start with its log, and is stopped" {
  export STUB_DEAF=1 ANALYTICS_CONNECT_TIMEOUT=2
  run bash "$script" start
  [ "$status" -eq 1 ]
  [[ "$output" == *"did not listen"* ]]
  [[ "$output" == *"server log line"* ]]
  ! ls "$ANALYTICS_STATE"/connect/*.pid 2>/dev/null
}

@test "a server that ignores TERM is killed after the timeout" {
  export STUB_STUBBORN=1 ANALYTICS_STOP_TIMEOUT=1
  bash "$script" start
  pid=$(cat "$ANALYTICS_STATE"/connect/*.pid)
  run bash "$script" stop
  [ "$status" -eq 0 ]
  sleep 0.2
  ! kill -0 "$pid" 2>/dev/null
}

@test "Ctrl-C while the server boots still stops it (analytics B4)" {
  export STUB_DEAF=1 ANALYTICS_CONNECT_TIMEOUT=30
  # Its own process group, as a terminal's foreground job: Ctrl-C sends
  # INT to the whole group. The server, started in the background as
  # spark-daemon.sh starts it, ignores INT, so only the trap stops it.
  set -m
  bash "$script" run true 3>&- &
  runner=$!
  set +m
  for _ in $(seq 100); do ls "$ANALYTICS_STATE"/connect/*.pid >/dev/null 2>&1 && break; sleep 0.1; done
  pid=$(cat "$ANALYTICS_STATE"/connect/*.pid)
  kill -INT -- "-$runner"
  wait "$runner" || true
  sleep 0.2
  ! kill -0 "$pid" 2>/dev/null
  grep -q '^stop ' "$CALLS"
}
