{{/*
Istio BackendTLSPolicy renderer using Gateway API v1.
Define policies under ingress.istioBackendTLSPolicies. For a Service,
targetRef.sectionName is the Service port name, not its numeric port.
ServiceEntry targets are supported with group: networking.istio.io.
*/}}
{{- define "harnesscommon.v2.renderIstioBackendTLSPolicy" }}
{{- $ := .ctx }}
{{- $ingress := $.Values.ingress | default dict }}
{{- if .ingress -}}
    {{- $ingress = .ingress }}
{{- end }}
{{- if dig "istio" "gatewayAPI" "enabled" false $.Values.global -}}
{{- $policies := dig "istioBackendTLSPolicies" list $ingress }}
{{- range $index, $policy := $policies }}
{{- $basePolicyName := dig "name" ((cat (coalesce $ingress.name $.Values.nameOverride $.Chart.Name | trunc 63 | trimSuffix "-") "-backend-tls-" $index) | nospace) $policy }}
{{- $policyName := printf "%s-istio" $basePolicyName }}
---
apiVersion: gateway.networking.k8s.io/v1
kind: BackendTLSPolicy
metadata:
  name: {{ $policyName }}
  namespace: {{ $.Release.Namespace }}
  {{- if $.Values.global.commonLabels }}
  labels:
    {{- include "harnesscommon.tplvalues.render" ( dict "value" $.Values.global.commonLabels "context" $ ) | nindent 4 }}
  {{- end }}
  {{- if or $.Values.global.commonAnnotations (dig "annotations" false $policy) }}
  annotations:
    {{- if $.Values.global.commonAnnotations }}
    {{- include "harnesscommon.tplvalues.render" ( dict "value" $.Values.global.commonAnnotations "context" $ ) | nindent 4 }}
    {{- end }}
    {{- if $policy.annotations }}
    {{- include "harnesscommon.tplvalues.render" ( dict "value" $policy.annotations "context" $ ) | nindent 4 }}
    {{- end }}
  {{- end }}
spec:
  targetRefs:
    - group: {{ $policy.targetRef.group | default "" | quote }}
      kind: {{ $policy.targetRef.kind | default "Service" }}
      name: {{ $policy.targetRef.name }}
      {{- if $policy.targetRef.sectionName }}
      sectionName: {{ $policy.targetRef.sectionName | quote }}
      {{- end }}
  validation:
    hostname: {{ $policy.validation.hostname | quote }}
    {{- if $policy.validation.caCertificateRefs }}
    caCertificateRefs:
      {{- range $ref := $policy.validation.caCertificateRefs }}
      - name: {{ $ref.name }}
        group: {{ $ref.group | default "" | quote }}
        kind: {{ $ref.kind | default "Secret" }}
      {{- end }}
    {{- end }}
    {{- if $policy.validation.wellKnownCACertificates }}
    wellKnownCACertificates: {{ $policy.validation.wellKnownCACertificates | quote }}
    {{- end }}
{{- end }}
{{- end }}
{{- end }}
