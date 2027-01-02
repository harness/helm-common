{{/* Apply nginx proxy-connect-timeout to each distinct upstream cluster. */}}
{{- define "harnesscommon.v2.renderIstioConnectTimeout" }}
{{- $ := .ctx }}
{{- $ingress := $.Values.ingress | default dict }}
{{- if .ingress -}}{{- $ingress = .ingress }}{{- end }}
{{- if dig "istio" "gatewayAPI" "enabled" false $.Values.global -}}
{{- $parentRef := $.Values.global.istio.gatewayAPI.parentRef -}}
{{- range $index, $object := $ingress.objects }}
{{- if eq (include "harnesscommon.utils.evalWhen" (dict "ctx" $ "when" (dig "when" dict $object)) | trim) "true" }}
{{- $annotations := dig "annotations" dict $object -}}
{{- $connectTimeout := dig "nginx.ingress.kubernetes.io/proxy-connect-timeout" "" $annotations -}}
{{- if and $parentRef $parentRef.name $connectTimeout }}
{{- $baseRouteName := dig "name" ((cat (coalesce $ingress.name $.Values.nameOverride $.Chart.Name | trunc 63 | trimSuffix "-") "-" $index) | nospace) $object }}
{{- $routeName := printf "%s-istio" $baseRouteName }}
{{- $clusters := dict }}
{{- range $path := $object.paths }}
{{- $serviceName := dig "backend" "service" "name" $.Chart.Name $path }}
{{- $servicePort := dig "istioGatewayAPI" "backend" "service" "port" (dig "istioGatewayAPI" "backend" "service" "port" (dig "backend" "service" "port" (dig "backend" "service" "port" $.Values.service.port $object) $path) $object) $path }}
{{- $key := printf "%s:%v" $serviceName $servicePort }}
{{- if not (hasKey $clusters $key) }}
{{- $_ := set $clusters $key (dict "service" $serviceName "port" $servicePort) }}
{{- end }}
{{- end }}
---
apiVersion: networking.istio.io/v1alpha3
kind: EnvoyFilter
metadata:
  name: {{ printf "%s-connect-timeout" $routeName | trunc 63 | trimSuffix "-" }}
  namespace: {{ $parentRef.namespace | default $.Release.Namespace }}
  {{- if $.Values.global.commonLabels }}
  labels:
    {{- include "harnesscommon.tplvalues.render" (dict "value" $.Values.global.commonLabels "context" $) | nindent 4 }}
  {{- end }}
  {{- if $.Values.global.commonAnnotations }}
  annotations:
    {{- include "harnesscommon.tplvalues.render" (dict "value" $.Values.global.commonAnnotations "context" $) | nindent 4 }}
  {{- end }}
spec:
  targetRefs:
    - group: gateway.networking.k8s.io
      kind: Gateway
      name: {{ include "harnesscommon.tplvalues.render" (dict "value" $parentRef.name "context" $) }}
  configPatches:
    {{- range $key, $cluster := $clusters }}
    - applyTo: CLUSTER
      match:
        context: GATEWAY
        cluster:
          service: {{ printf "%s.%s.svc.cluster.local" $cluster.service $.Release.Namespace | quote }}
          portNumber: {{ $cluster.port }}
      patch:
        operation: MERGE
        value:
          connect_timeout: {{ printf "%ss" (toString $connectTimeout) | quote }}
    {{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
