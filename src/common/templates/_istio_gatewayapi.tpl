{{/*
Render all Istio Gateway API routes independently of Envoy Gateway routes.

USAGE:
{{- include "harnesscommon.v2.renderIstioGatewayAPI" (dict "ctx" $) }}
*/}}
{{- define "harnesscommon.v2.renderIstioGatewayAPI" }}
{{- if dig "istio" "gatewayAPI" "enabled" false .ctx.Values.global -}}
{{- include "harnesscommon.v2.renderIstioHTTPRoute" . }}
{{- include "harnesscommon.v2.renderIstioBodySize" . }}
{{- include "harnesscommon.v2.renderIstioConnectTimeout" . }}
{{- include "harnesscommon.v2.renderIstioBackendTLSPolicy" . }}
{{- include "harnesscommon.v2.renderIstioGRPCRoute" . }}
{{- include "harnesscommon.v2.renderIstioTCPRoute" . }}
{{- include "harnesscommon.v2.renderIstioTLSRoute" . }}
{{- include "harnesscommon.v2.renderIstioUDPRoute" . }}
{{- end }}
{{- end }}
