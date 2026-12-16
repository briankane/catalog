package main

// _tenancy holds a team to its own namespace's logs, whoever writes its Fluent Bit objects: KubeVela for an
// Application, or a user. It reads what an object says, not who wrote it, so an Application's k8s-objects component is
// refused the same as kubectl. Outside the fluent namespace it admits what the fluent-bit definitions render and nothing
// else: an Output to one of the sinks below, with values Fluent Bit always loads, grep and throttle Filters of the drop
// and rate shapes the pipeline writes, and FluentBitConfigs that select by label. A value Fluent Bit refuses at load
// stops the agent on every node, so values are held to shapes that always load, not just checked for type.
_tenancy: [{
	apiVersion: "admissionregistration.k8s.io/v1"
	kind:       "ValidatingAdmissionPolicy"
	metadata: name: "fluent-bit-tenancy"
	spec: {
		failurePolicy: "Fail"
		matchConstraints: resourceRules: [{
			apiGroups: ["fluentbit.fluent.io"]
			apiVersions: ["*"]
			operations: ["CREATE", "UPDATE"]
			resources: ["outputs", "filters", "fluentbitconfigs", "parsers", "multilineparsers", "fluentbits", "collectors"]
		}]
		variables: [{
			name:       "kind"
			expression: "request.kind.kind"
		}, {
			// The sinks a namespaced Output may send to, each with the fields it may set.
			name: "sinks"
			expression: #"""
				{
				  'loki': ['host', 'port', 'uri', 'tls', 'httpUser', 'httpPassword', 'bearerToken', 'tenantID', 'labels', 'lineFormat'],
				  'opentelemetry': ['host', 'port', 'logsUri', 'tls', 'httpUser', 'httpPassword', 'header'],
				  'es': ['host', 'port', 'index', 'tls', 'httpUser', 'httpPassword', 'suppressTypeName', 'replaceDots'],
				  'opensearch': ['host', 'port', 'index', 'tls', 'httpUser', 'httpPassword', 'suppressTypeName', 'replaceDots'],
				  'http': ['host', 'port', 'uri', 'format', 'tls', 'httpUser', 'httpPassword', 'headers'],
				  'splunk': ['host', 'port', 'tls', 'splunkToken', 'eventIndex'],
				  'datadog': ['host', 'tls', 'compress', 'apikey', 'dd_service', 'dd_source', 'dd_tags'],
				  'forward': ['host', 'port', 'tls', 'username', 'password'],
				  'null': []
				}
				"""#
		}, {
			// The Output's fields outside its sink's list, as spec.<sink>.<field>.
			name: "outputFields"
			expression: #"""
				variables.kind != 'Output' ? [] :
				object.spec.filter(p, p in variables.sinks)
				  .map(p, object.spec[p].filter(k, !(k in variables.sinks[p])).map(k, 'spec.' + p + '.' + k).join(', '))
				  .filter(s, s != '')
				"""#
		}, {
			// The Output's values Fluent Bit could refuse at load, as spec.<sink>.<field>.
			name: "outputValues"
			expression: #"""
				variables.kind != 'Output' ? [] :
				object.spec.filter(p, p in variables.sinks).map(p, object.spec[p].filter(k,
				  (k == 'host' && !string(object.spec[p][k]).matches(r'^[A-Za-z0-9]([-.A-Za-z0-9]*[A-Za-z0-9])?$')) ||
				  (k in ['uri', 'logsUri'] && !string(object.spec[p][k]).matches(r'^/[-A-Za-z0-9/_.~]*$')) ||
				  (k in ['index', 'eventIndex'] && !string(object.spec[p][k]).matches(r'^[a-z0-9][-_.a-z0-9]*$')) ||
				  (k in ['dd_service', 'dd_source', 'dd_tags'] && !string(object.spec[p][k]).matches(r'^[-A-Za-z0-9_:,./]*$')) ||
				  (k == 'compress' && string(object.spec[p][k]) != 'gzip') ||
				  (k == 'suppressTypeName' && !(string(object.spec[p][k]) in ['On', 'Off', 'true', 'false'])) ||
				  (k == 'labels' && !object.spec[p][k].all(l, l.matches(r"^[A-Za-z_][A-Za-z0-9_]*=(\$[A-Za-z_][A-Za-z0-9_]*(\['[-A-Za-z0-9_./]+'\])*|[-A-Za-z0-9_./]+)$"))) ||
				  (k in ['header', 'headers'] && !object.spec[p][k].all(h, h.matches(r'^[A-Za-z0-9][-A-Za-z0-9]*$') && !string(object.spec[p][k][h]).contains('$'))) ||
				  (k == 'tls' && p != 'datadog' && !object.spec[p][k].all(t, t == 'verify'))
				).map(k, 'spec.' + p + '.' + k).join(', ')).filter(s, s != '')
				"""#
		}, {
			// The Filter's plugins other than grep and throttle, and grep or throttle fields other than the shapes the
			// pipeline writes.
			name: "filterPlugins"
			expression: #"""
				variables.kind != 'Filter' || !has(object.spec.filters) ? [] :
				object.spec.filters.map(f, f.filter(k, !(k in ['grep', 'throttle']) ||
				  (k == 'grep' && !f[k].all(g, g == 'exclude')) ||
				  (k == 'throttle' && !f[k].all(t, t in ['rate', 'window', 'interval', 'printStatus'])))
				).filter(l, size(l) > 0).map(l, l.join(', '))
				"""#
		}, {
			// The grep and throttle values Fluent Bit could refuse at load: a grep exclude is a level list or a path list,
			// whose regexes always compile.
			name: "filterValues"
			expression: #"""
				variables.kind != 'Filter' || !has(object.spec.filters) ? [] :
				object.spec.filters.filter(f, ('grep' in f && 'exclude' in f.grep && !(
				    f.grep.exclude.matches(r'^level \^\(\?i:[a-z]+(\|[a-z]+)*\)\$$') ||
				    f.grep.exclude.matches(r'^log \(\?:([-A-Za-z0-9/_]|\\\.)+(\|([-A-Za-z0-9/_]|\\\.)+)*\)$'))) ||
				  ('throttle' in f && (
				    ('rate' in f.throttle && int(f.throttle.rate) < 1) ||
				    ('window' in f.throttle && int(f.throttle.window) < 1) ||
				    ('interval' in f.throttle && !string(f.throttle.interval).matches(r'^[1-9][0-9]*[smhd]$'))))
				).map(f, 'grep' in f ? 'grep exclude ' + f.grep.exclude : 'throttle')
				"""#
		}, {
			// The FluentBitConfig's selectors that aren't plain label matches.
			name: "configSelectors"
			expression: #"""
				variables.kind != 'FluentBitConfig' ? [] :
				object.spec.filter(s, s != 'service' && (
				  !(s in ['filterSelector', 'outputSelector', 'parserSelector', 'clusterParserSelector', 'multilineParserSelector', 'clusterMultilineParserSelector']) ||
				  !object.spec[s].all(m, m == 'matchLabels') ||
				  ('matchLabels' in object.spec[s] && !object.spec[s].matchLabels.all(k,
				    k.matches(r'^([a-z0-9]([-a-z0-9]*[a-z0-9])?(\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*/)?[A-Za-z0-9]([-A-Za-z0-9_.]{0,61}[A-Za-z0-9])?$') &&
				    object.spec[s].matchLabels[k].matches(r'^([A-Za-z0-9]([-A-Za-z0-9_.]{0,61}[A-Za-z0-9])?)?$'))))).map(s, 'spec.' + s)
				"""#
		}]
		validations: [{
			// A FluentBit or Collector runs an agent of the image it names, with the node's paths mounted and a
			// ClusterRole of the rules it lists; parsers hold regexes Fluent Bit compiles at load.
			expression:        "!(variables.kind in ['FluentBit', 'Collector', 'Parser', 'MultilineParser'])"
			messageExpression: "variables.kind + ' is refused outside the fluent namespace: the platform runs the agents, and their parsers'"
			reason:            "Forbidden"
		}, {
			// The operator prefixes a namespaced matchRegex with the namespace's hash, ungrouped, so an alternation reaches
			// every namespace's records.
			expression: "!(variables.kind in ['Output', 'Filter']) || !has(object.spec.matchRegex)"
			message:    "spec.matchRegex is refused outside the fluent namespace, as it can reach past the namespace's own logs: use spec.match"
			reason:     "Forbidden"
		}, {
			expression:        "variables.kind != 'Output' || (object.spec.all(k, k in ['match', 'retry_limit'] || k in variables.sinks) && object.spec.filter(k, k in variables.sinks).size() == 1)"
			messageExpression: "'an Output outside the fluent namespace sets match, retry_limit, and one sink of loki, opentelemetry, es, opensearch, http, splunk, datadog, forward or null: ' + (object.spec.filter(k, !(k in ['match', 'retry_limit'] || k in variables.sinks)).size() > 0 ? 'spec.' + object.spec.filter(k, !(k in ['match', 'retry_limit'] || k in variables.sinks)).join(', spec.') + ' is refused' : 'it has ' + string(object.spec.filter(k, k in variables.sinks).size()) + ' sinks')"
			reason:            "Forbidden"
		}, {
			expression: "variables.kind != 'Output' || ((!has(object.spec.match) || object.spec.match.matches(r'^[-A-Za-z0-9_.*]+$')) && (!has(object.spec.retry_limit) || object.spec.retry_limit.matches(r'^([0-9]+|no_limits|no_retries)$')))"
			message:    "spec.match is a tag pattern of letters, digits, _ . - and *, and spec.retry_limit a number, no_limits or no_retries, outside the fluent namespace"
			reason:     "Invalid"
		}, {
			expression:        "size(variables.outputFields) == 0"
			messageExpression: "variables.outputFields.join(', ') + ' is refused outside the fluent namespace: the agents send there as the platform, on every node'"
			reason:            "Forbidden"
		}, {
			expression:        "size(variables.outputValues) == 0"
			messageExpression: "variables.outputValues.join(', ') + ' has a value Fluent Bit may refuse at load, which stops the agent on every node: a host name, a path from /, a lower-case index, header names of letters and digits and values with no $, which Fluent Bit would read from the agents' environment, tls verify only, Loki labels as name=value or name=$record[\\'key\\']'"
			reason:            "Invalid"
		}, {
			expression:        "variables.kind != 'Filter' || (object.spec.all(k, k in ['match', 'filters']) && (!has(object.spec.match) || object.spec.match.matches(r'^[-A-Za-z0-9_.*]+$')))"
			messageExpression: "'a Filter outside the fluent namespace sets match and filters only, match a tag pattern: ' + object.spec.filter(k, !(k in ['match', 'filters'])).map(k, 'spec.' + k).join(', ') + (has(object.spec.match) && !object.spec.match.matches(r'^[-A-Za-z0-9_.*]+$') ? ' spec.match' : '') + ' refused'"
			reason:            "Forbidden"
		}, {
			expression:        "size(variables.filterPlugins) == 0"
			messageExpression: "'spec.filters ' + variables.filterPlugins.join(', ') + ' is refused outside the fluent namespace: a Filter there is a grep exclude or a throttle, which only drop the namespace\\'s own logs'"
			reason:            "Forbidden"
		}, {
			expression:        "size(variables.filterValues) == 0"
			messageExpression: "'spec.filters ' + variables.filterValues.join(', ') + ' is refused outside the fluent namespace: a grep exclude is level ^(?i:a|b)$ or log (?:/a|/b) over letters, digits, / _ - and escaped dots, and a throttle counts from 1, so Fluent Bit always loads them'"
			reason:            "Invalid"
		}, {
			// Its service sets the key the namespace's routing reads, emitterRuleKey, so another value takes other
			// namespaces' logs.
			expression: "variables.kind != 'FluentBitConfig' || !has(object.spec.service)"
			message:    "spec.service is refused outside the fluent namespace: its emitterRuleKey decides which logs the namespace takes"
			reason:     "Forbidden"
		}, {
			expression:        "size(variables.configSelectors) == 0"
			messageExpression: "variables.configSelectors.join(', ') + ' is refused outside the fluent namespace: a FluentBitConfig there selects with matchLabels of valid label keys and values only'"
			reason:            "Invalid"
		}]
	}
}, {
	apiVersion: "admissionregistration.k8s.io/v1"
	kind:       "ValidatingAdmissionPolicyBinding"
	metadata: name: "fluent-bit-tenancy"
	spec: {
		policyName: "fluent-bit-tenancy"
		validationActions: ["Deny"]
		matchResources: namespaceSelector: matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "NotIn", values: ["fluent"]}]
	}
}]
