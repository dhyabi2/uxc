#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SKILL_DIR="${ROOT_DIR}/skills/nano-rpc-openapi-skill"
SKILL_FILE="${SKILL_DIR}/SKILL.md"
OPENAI_FILE="${SKILL_DIR}/agents/openai.yaml"
USAGE_FILE="${SKILL_DIR}/references/usage-patterns.md"
SCHEMA_FILE="${SKILL_DIR}/references/nano-rpc-read.openapi.json"

fail() {
  printf '[validate] error: %s\n' "$*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || fail "required command not found: $1"
}

need_cmd jq
need_cmd rg

for file in "${SKILL_FILE}" "${OPENAI_FILE}" "${USAGE_FILE}" "${SCHEMA_FILE}"; do
  [[ -f "${file}" ]] || fail "missing required file: ${file}"
done

jq -e '.openapi and .paths and .components' "${SCHEMA_FILE}" >/dev/null 2>&1 || fail 'invalid OpenAPI schema JSON or missing .openapi/.paths/.components'
jq -e '.paths["/proxy"].post.requestBody.content["application/json"].schema.oneOf | length == 9' "${SCHEMA_FILE}" >/dev/null 2>&1 || fail 'OpenAPI schema missing the nine read-only action variants on post:/proxy'
# Every action enum value of every variant that oneOf actually references must match the read-only list
# exactly, so an extra enum value (e.g. a write action appended after a read one) fails validation.
expected_actions='["account_balance","account_history","account_info","account_key","account_representative","block_count","block_info","receivable","version"]'
actual_actions="$(jq -c '. as $doc
  | [.paths["/proxy"].post.requestBody.content["application/json"].schema.oneOf[]
     | ."$ref" // error("oneOf variant without $ref")
     | ltrimstr("#/components/schemas/") as $name
     | ($doc.components.schemas[$name] // error("unresolved $ref: \($name)"))
     | .properties.action.enum // error("variant \($name) has no action enum")
     | if length == 0 then error("variant \($name) has an empty action enum") else .[] end]
  | sort' "${SCHEMA_FILE}" 2>&1)" || fail "cannot read action enums: ${actual_actions}"
[[ "${actual_actions}" == "${expected_actions}" ]] || fail "OpenAPI action enums must be exactly the nine read-only actions; got ${actual_actions}"

rg -q '^name:\s*nano-rpc-openapi-skill\s*$' "${SKILL_FILE}" || fail 'invalid skill name'
rg -q '^description:\s*.+' "${SKILL_FILE}" || fail 'missing description'
rg -q 'command -v nano-rpc-openapi-cli' "${SKILL_FILE}" || fail 'missing link-first command check'
rg -q 'uxc link nano-rpc-openapi-cli https://node.somenano.com --schema-url ' "${SKILL_FILE}" || fail 'missing fixed link create command with schema-url'
rg -F -q 'nano-rpc-openapi-cli post:/proxy -h' "${SKILL_FILE}" || fail 'missing operation-level help example'
rg -q 'Treat this v1 skill as read-only' "${SKILL_FILE}" || fail 'missing read-only guardrail'
rg -q '1 XNO = 10\^30 raw' "${SKILL_FILE}" || fail 'missing raw unit guardrail'

if rg -q -- "--args\\s+'\\{" "${SKILL_FILE}" "${USAGE_FILE}"; then
  fail 'found banned legacy JSON argument pattern'
fi

rg -q '^\s*display_name:\s*"Nano Node RPC"\s*$' "${OPENAI_FILE}" || fail 'missing display_name'
rg -q '^\s*short_description:\s*".+"\s*$' "${OPENAI_FILE}" || fail 'missing short_description'
rg -q '^\s*default_prompt:\s*".*\$nano-rpc-openapi-skill.*"\s*$' "${OPENAI_FILE}" || fail 'default_prompt must mention $nano-rpc-openapi-skill'

echo "skills/nano-rpc-openapi-skill validation passed"
