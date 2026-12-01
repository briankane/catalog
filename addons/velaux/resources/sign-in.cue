package main

import (
	"encoding/yaml"
	"strconv"
	"strings"
)

signIn: [
	if parameter["sso"] != _|_ {"--sso=" + strconv.FormatBool(parameter["sso"])},
	if parameter["disablePasswordLogin"] != _|_ {"--disable-password-login=" + strconv.FormatBool(parameter["disablePasswordLogin"])},
	if parameter["publicURL"] != _|_ {"--public-url=" + parameter["publicURL"]},
	if parameter["dexServer"] != _|_ {"--dex-server=" + parameter["dexServer"]},
	if parameter["dexConfigSecret"] != _|_ {"--dex-config-secret=" + parameter["dexConfigSecret"]},
	if parameter["portalAllowedConnectors"] != _|_ {"--portal-allowed-connectors=" + strings.Join(parameter["portalAllowedConnectors"], ",")},
	if parameter["portalRequiredGroups"] != _|_ {"--portal-required-groups=" + strings.Join(parameter["portalRequiredGroups"], ",")},
	if parameter["initAdminSecret"] != _|_ {"--init-admin-secret=vela-system/" + parameter["initAdminSecret"]},
]

// The platform roles groups grant, the addon's alone: VelaUX's UI keeps its
// group mappings in another ConfigMap, so dropping platformRoles leaves them.
signInGroups: [{
	type: "k8s-objects"
	name: "velaux-sign-in-groups"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      platformRolesConfigMap
			namespace: "vela-system"
		}
		data: platformRoles: yaml.Marshal(*parameter["platformRoles"] | {})
	}]
}]
