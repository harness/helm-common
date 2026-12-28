{{/*
Print migration suggestions for nginx annotations that require explicit Istio configuration.
Does NOT auto-translate annotations or execute nginx snippets.
*/}}
{{- define "harnesscommon.v2.printIstioGatewayAPIMigrationSuggestions" }}
{{- $ := .ctx }}
{{- $routeName := .routeName }}
{{- $annotations := .annotations }}
{{- if dig "istio" "gatewayAPI" "enabled" false $.Values.global -}}
{{- $suggestions := list }}
{{- $annotation := "nginx.ingress.kubernetes.io/backend-protocol" }}
{{- if hasKey $annotations $annotation }}
  {{- $value := get $annotations $annotation }}
  {{- $suggestion := dict "annotation" $annotation "value" $value }}
  {{- if eq (upper (toString $value)) "HTTPS" }}
    {{- $_ := set $suggestion "config" (printf "# HTTPS backends need explicit certificate validation.\n# sectionName is the Service port name, not its numeric port.\n# Replace the placeholder target and hostname, and choose System trust or caCertificateRefs.\ningress:\n  istioBackendTLSPolicies:\n    - name: \"%s-backend-tls\"\n      targetRef:\n        name: \"<backend-service>\"\n        sectionName: \"<service-port-name>\"\n      validation:\n        hostname: \"<backend-certificate-hostname>\"\n        wellKnownCACertificates: \"System\"" $routeName) }}
  {{- else }}
    {{- $_ := set $suggestion "config" (printf "# backend-protocol %q has no generic Istio annotation translation.\n# Use protocol-compatible Service port name/appProtocol settings and route configuration.\n# For gRPC method matching, use ingress.grpcRoutes.\n# For HTTP/2 cleartext, configure the Service port appProtocol as kubernetes.io/h2c where supported.\n# No protocol policy is generated automatically." $value) }}
  {{- end }}
  {{- $suggestions = append $suggestions $suggestion }}
{{- end }}

{{- $annotation = "nginx.ingress.kubernetes.io/server-alias" }}
{{- if hasKey $annotations $annotation }}
  {{- $value := get $annotations $annotation }}
  {{- $suggestion := dict "annotation" $annotation "value" $value }}
  {{- $aliasList := "" }}
  {{- range $alias := splitList " " (trim $value) }}
    {{- $alias = trim $alias }}
    {{- if $alias }}
      {{- $aliasList = printf "%s          - %s\n" $aliasList ($alias | quote) }}
    {{- end }}
  {{- end }}
  {{- $_ := set $suggestion "config" (printf "# Aliases are split on whitespace below. Review every entry before applying.\n# Gateway API supports exact DNS names and wildcards such as *.example.com, not nginx regex aliases.\ningress:\n  objects:\n    - name: \"%s\"\n      istioGatewayAPI:\n        additionalHostnames:\n%s" $routeName (trimSuffix "\n" $aliasList)) }}
  {{- $suggestions = append $suggestions $suggestion }}
{{- end }}

{{- $annotation = "nginx.ingress.kubernetes.io/upstream-vhost" }}
{{- if hasKey $annotations $annotation }}
  {{- $value := get $annotations $annotation }}
  {{- $suggestion := dict "annotation" $annotation "value" $value }}
  {{- $_ := set $suggestion "config" (printf "# This rewrites the upstream Host/:authority without changing route host matching.\ningress:\n  objects:\n    - name: \"%s\"\n      istioGatewayAPI:\n        upstreamHostOverride: \"%s\"" $routeName $value) }}
  {{- $suggestions = append $suggestions $suggestion }}
{{- end }}

{{- $annotation = "nginx.ingress.kubernetes.io/whitelist-source-range" }}
{{- if hasKey $annotations $annotation }}
  {{- $value := get $annotations $annotation }}
  {{- $suggestion := dict "annotation" $annotation "value" $value }}
  {{- $parentRef := dig "istio" "gatewayAPI" "parentRef" dict $.Values.global }}
  {{- $gatewayName := dig "name" "<istio-gateway-name>" $parentRef }}
  {{- $gatewayNamespace := dig "namespace" $.Release.Namespace $parentRef }}
  {{- $cidrList := "" }}
  {{- range $cidr := splitList "," $value }}
    {{- $cidr = trim $cidr }}
    {{- if $cidr }}
      {{- $cidrList = printf "%s              - %s\n" $cidrList ($cidr | quote) }}
    {{- end }}
  {{- end }}
  {{- $_ := set $suggestion "config" (printf "# Apply a reviewed AuthorizationPolicy as a separate manifest, not as helm-common values.\n# This example is Gateway-scoped: review its effect on every route attached to that Gateway.\n# remoteIpBlocks uses X-Forwarded-For or PROXY protocol; configure gatewayTopology.numTrustedProxies correctly.\n# Use ipBlocks instead when matching the direct packet source address, such as externalTrafficPolicy: Local.\n# Review interactions with other ALLOW policies before applying.\napiVersion: security.istio.io/v1\nkind: AuthorizationPolicy\nmetadata:\n  name: \"%s-istio-ip-allowlist\"\n  namespace: \"%s\"\nspec:\n  targetRef:\n    group: gateway.networking.k8s.io\n    kind: Gateway\n    name: \"%s\"\n  action: ALLOW\n  rules:\n    - from:\n        - source:\n            remoteIpBlocks:\n%s" $routeName $gatewayNamespace $gatewayName (trimSuffix "\n" $cidrList)) }}
  {{- $suggestions = append $suggestions $suggestion }}
{{- end }}

{{- $annotation = "nginx.ingress.kubernetes.io/configuration-snippet" }}
{{- if hasKey $annotations $annotation }}
  {{- $value := get $annotations $annotation }}
  {{- $suggestion := dict "annotation" $annotation "value" $value }}
  {{- if regexMatch "proxy_set_header" $value }}
    {{- $_ := set $suggestion "config" (printf "# Detected: %s\n# Manual translation required for nginx config.\n# If setting headers, use:\n\ningress:\n  objects:\n    - name: \"%s\"\n      istioGatewayAPI:\n        requestHeaders:\n          set:\n            - name: \"X-Header-Name\"\n              value: \"header-value\"" (trim $value) $routeName) }}
  {{- else }}
    {{- $_ := set $suggestion "config" (printf "# Detected: %s\n# Manual translation required - arbitrary nginx snippets are not supported.\n# Use an Istio HTTPRoute or EnvoyFilter equivalent." (trim $value)) }}
  {{- end }}
  {{- $suggestions = append $suggestions $suggestion }}
{{- end }}
{{- $annotation = "nginx.ingress.kubernetes.io/server-snippet" }}
{{- if hasKey $annotations $annotation }}
  {{- $value := get $annotations $annotation }}
  {{- $suggestion := dict "annotation" $annotation "value" $value }}
  {{- $_ := set $suggestion "config" (printf "# Detected: %s\n# Manual translation required for nginx config.\n# For request timeouts, use the supported annotations:\n\ningress:\n  objects:\n    - name: \"%s\"\n      annotations:\n        nginx.ingress.kubernetes.io/proxy-read-timeout: \"3600\"\n        nginx.ingress.kubernetes.io/proxy-send-timeout: \"3600\"\n\n# Other directives require an explicit Istio HTTPRoute or EnvoyFilter equivalent." (trim $value) $routeName) }}
  {{- $suggestions = append $suggestions $suggestion }}
{{- end }}
{{- if $suggestions }}
---
# ========================================================================
# ISTIO GATEWAY API MIGRATION SUGGESTION for route: {{ $routeName }}
# ========================================================================
# The following nginx-ingress annotations were detected:
#
{{- range $idx, $suggestion := $suggestions }}
# {{ add $idx 1 }}. {{ $suggestion.annotation }}: {{ $suggestion.value | quote }}
#    Review and apply the appropriate configuration:
#
{{ $suggestion.config | nindent 1 | replace "\n" "\n#    " | trimSuffix "#    " }}
#
{{- end }}
# These suggestions are not applied automatically. Review and translate them explicitly.
# ========================================================================
{{- end }}
{{- end }}
{{- end }}
