#!/usr/bin/env bash
# Checks that the aggregator's copy of the OpenTelemetry VRL (_otelFields, _otlpRecord, _clickhouseRow) matches the
# addon's template.cue, which the relay uses. Exit 0 when they match.
set -euo pipefail
cd "$(dirname "$0")/../.."
extract() { # file: the three blocks, tabs stripped
  awk '/^\t*\/\/ _otelFields reads an event/{on=1} /^\t*#RelaySink: \{/{on=0} /^\t_sinks: \{/{on=0} on' "$1" | sed 's/^\t*//' | grep -v '^$'
}
a=$(extract template.cue)
b=$(extract crates/vector/v1alpha1/definitions/aggregator.cue | grep -v '^// Kept in step with')
if [ "$a" = "$b" ]; then echo "otel vrl: relay and aggregator match"; exit 0; fi
echo "otel vrl: the aggregator's copy differs from template.cue:" >&2
diff <(echo "$a") <(echo "$b") >&2 || true
exit 1
