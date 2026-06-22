#!/usr/bin/env bash
# =============================================================================
# requests.sh  —  PetStore V3 (REST/JSON) + DNE Calculator (SOAP) traffic generator
# =============================================================================
# Sends a representative set of requests covering both REST and SOAP services
# and reports pass/fail per request.
#
# Each service runs as a separate WireMock OSS instance on its own port:
#   PetStore  (REST)  — default http://localhost:8080
#   Calculator (SOAP) — default http://localhost:8090
#
# Used as the SUT (System Under Test) standin during all three demo phases:
#   1. Proxy recording  — requests flow through WireMock to the live sandbox
#   2. Static playback  — requests hit WireMock's recorded/hand-crafted stubs
#   3. Dynamic playback — requests hit WireMock's response-templated stubs
#
# USAGE
#   ./requests.sh [PETSTORE_URL] [CALCULATOR_URL]
#
# EXAMPLES
#   ./requests.sh                                        # both defaults
#   ./requests.sh http://localhost:8080 http://localhost:8090
#   ./requests.sh http://localhost:9090/api/v3 http://localhost:8090   # Phase 0 petstore live
# =============================================================================

PETSTORE_URL="${1:-http://localhost:8080}"
PETSTORE_URL="${PETSTORE_URL%/}"   # strip trailing slash

CALCULATOR_URL="${2:-http://localhost:8090}"
CALCULATOR_URL="${CALCULATOR_URL%/}"   # strip trailing slash

# ── Colours ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

PASS=0; FAIL=0

section() { echo -e "\n${BOLD}${YELLOW}── $* ──${RESET}"; }

# Send one request, print a labelled PASS/FAIL line.
# Usage: req <METHOD> <PATH> <EXPECTED_STATUS> [curl args...]
req() {
  local method="$1" path="$2" expected="$3"; shift 3
  local url="${PETSTORE_URL}${path}"
  local http_code

  http_code=$(curl -s -o /dev/null -w "%{http_code}" \
    -X "${method}" \
    -H "Accept: application/json" \
    -H "Content-Type: application/json" \
    "$@" "${url}")

  if [[ "${http_code}" == "${expected}" ]]; then
    echo -e "  ${GREEN}PASS${RESET} [${http_code}]  ${method} ${path}"
    (( PASS++ )) || true
  else
    echo -e "  ${RED}FAIL${RESET} [got ${http_code}, expected ${expected}]  ${method} ${path}"
    (( FAIL++ )) || true
  fi
}

# Send one SOAP request to /calculator.asmx and print a labelled PASS/FAIL line.
# Usage: soap_req <label> <EXPECTED_STATUS> <operation> <soap_body>
soap_req() {
  local label="$1" expected="$2" operation="$3" body="$4"
  local url="${CALCULATOR_URL}/calculator.asmx"
  local http_code

  http_code=$(curl -s -o /dev/null -w "%{http_code}" \
    -X POST \
    -H "Content-Type: text/xml; charset=utf-8" \
    -H "SOAPAction: \"http://tempuri.org/${operation}\"" \
    -d "${body}" \
    "${url}")

  if [[ "${http_code}" == "${expected}" ]]; then
    echo -e "  ${GREEN}PASS${RESET} [${http_code}]  SOAP ${label}"
    (( PASS++ )) || true
  else
    echo -e "  ${RED}FAIL${RESET} [got ${http_code}, expected ${expected}]  SOAP ${label}"
    (( FAIL++ )) || true
  fi
}

# =============================================================================
# Request suite
# Covers: GET / POST / PUT  •  path params  •  query params  •  request bodies
#         SOAP POST  •  SOAP body element matching via XPath
# =============================================================================

echo -e "\n${BOLD}${CYAN}PetStore V3 (REST) + DNE Calculator (SOAP) — Traffic Generator${RESET}"
echo -e "  PetStore   (REST): ${BOLD}${PETSTORE_URL}${RESET}"
echo -e "  Calculator (SOAP): ${BOLD}${CALCULATOR_URL}${RESET}\n"

# ── Pet: POST (create) ────────────────────────────────────────────────────────
# Three pets with different names, categories, tags, and statuses so that
# WireMock records distinct stubs for each request body variant.

section "POST /pet — create (request body drives the recorded response)"

req POST /pet 200 -d '{
  "id": 10001,
  "name": "Buddy",
  "category": {"id": 1, "name": "Dogs"},
  "photoUrls": ["https://example.com/buddy.jpg"],
  "tags": [{"id": 0, "name": "friendly"}, {"id": 1, "name": "trained"}],
  "status": "available"
}'

req POST /pet 200 -d '{
  "id": 10002,
  "name": "Whiskers",
  "category": {"id": 2, "name": "Cats"},
  "photoUrls": ["https://example.com/whiskers.jpg"],
  "tags": [{"id": 2, "name": "indoor"}],
  "status": "pending"
}'

req POST /pet 200 -d '{
  "id": 10003,
  "name": "Tweety",
  "category": {"id": 3, "name": "Birds"},
  "photoUrls": ["https://example.com/tweety.jpg"],
  "tags": [{"id": 3, "name": "singing"}],
  "status": "sold"
}'

# ── Pet: GET by ID (path parameter) ──────────────────────────────────────────

section "GET /pet/{petId} — path parameter selects the response"

req GET /pet/10001 200
req GET /pet/10002 200
req GET /pet/10003 200

# ── Pet: PUT (update) ─────────────────────────────────────────────────────────
# Same IDs as above but different status/name values to prove the request
# body content determines the response.

section "PUT /pet — update (request body fields drive the response)"

req PUT /pet 200 -d '{
  "id": 10001,
  "name": "Buddy (updated)",
  "category": {"id": 1, "name": "Dogs"},
  "photoUrls": ["https://example.com/buddy.jpg"],
  "tags": [{"id": 0, "name": "friendly"}, {"id": 1, "name": "trained"}],
  "status": "pending"
}'

req PUT /pet 200 -d '{
  "id": 10002,
  "name": "Whiskers (updated)",
  "category": {"id": 2, "name": "Cats"},
  "photoUrls": ["https://example.com/whiskers.jpg"],
  "tags": [{"id": 2, "name": "indoor"}],
  "status": "available"
}'

# ── Pet: GET findByStatus (query parameter) ───────────────────────────────────
# Each status value produces a different filtered list — three separate stubs.

section "GET /pet/findByStatus?status=… — query param filters the result set"

req GET "/pet/findByStatus?status=available" 200
req GET "/pet/findByStatus?status=pending"   200
req GET "/pet/findByStatus?status=sold"      200

# ── Pet: GET findByTags (query parameter) ─────────────────────────────────────

section "GET /pet/findByTags?tags=… — query param selects pets by tag"

req GET "/pet/findByTags?tags=friendly" 200
req GET "/pet/findByTags?tags=indoor"   200
req GET "/pet/findByTags?tags=singing"  200

# ── Store: inventory ──────────────────────────────────────────────────────────

section "GET /store/inventory — aggregate response, no parameters"

req GET /store/inventory 200

# ── Store: order lifecycle ────────────────────────────────────────────────────

section "POST /store/order — request body (petId, quantity, status) drives response"

req POST /store/order 200 -d '{
  "id": 20001,
  "petId": 10001,
  "quantity": 1,
  "shipDate": "2026-06-25T09:00:00.000+00:00",
  "status": "placed",
  "complete": false
}'

section "GET /store/order/{orderId} — path parameter"

req GET /store/order/20001 200
req GET /store/order/1     200

# ── User: login (multiple query parameters) ───────────────────────────────────

section "GET /user/login?username=…&password=… — multiple query params"

req GET "/user/login?username=user1&password=password1" 200

section "GET /user/logout"

req GET /user/logout 200

# ── User: GET by username (path parameter) ────────────────────────────────────

section "GET /user/{username} — path parameter variation"

req GET /user/user1 200
req GET /user/user2 200

# ── User: PUT (update) ────────────────────────────────────────────────────────

section "PUT /user/{username} — path param + request body drives response"

req PUT /user/user1 200 -d '{
  "id": 1,
  "username": "user1",
  "firstName": "John",
  "lastName": "Updated",
  "email": "john.updated@example.com",
  "password": "newpassword",
  "phone": "+1-555-9999",
  "userStatus": 1
}'

# ── DNE Calculator SOAP ───────────────────────────────────────────────────────
# All four arithmetic operations via SOAP 1.1.
# Stubs match on: Content-Type header + XPath operation element + XPath intA/intB values.
# Live target for proxy recording: http://www.dneonline.com/calculator.asmx

ADD_ENVELOPE='<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body><Add xmlns="http://tempuri.org/"><intA>%s</intA><intB>%s</intB></Add></soap:Body></soap:Envelope>'
SUB_ENVELOPE='<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body><Subtract xmlns="http://tempuri.org/"><intA>%s</intA><intB>%s</intB></Subtract></soap:Body></soap:Envelope>'
MUL_ENVELOPE='<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body><Multiply xmlns="http://tempuri.org/"><intA>%s</intA><intB>%s</intB></Multiply></soap:Body></soap:Envelope>'
DIV_ENVELOPE='<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body><Divide xmlns="http://tempuri.org/"><intA>%s</intA><intB>%s</intB></Divide></soap:Body></soap:Envelope>'

section "POST /calculator.asmx Add — intA/intB SOAP body elements drive the response"

# shellcheck disable=SC2059
soap_req "Add(10,5)=15"     200 "Add"      "$(printf "$ADD_ENVELOPE" 10  5)"
# shellcheck disable=SC2059
soap_req "Add(100,200)=300" 200 "Add"      "$(printf "$ADD_ENVELOPE" 100 200)"

section "POST /calculator.asmx Subtract"

# shellcheck disable=SC2059
soap_req "Subtract(20,5)=15"     200 "Subtract" "$(printf "$SUB_ENVELOPE" 20  5)"
# shellcheck disable=SC2059
soap_req "Subtract(500,200)=300" 200 "Subtract" "$(printf "$SUB_ENVELOPE" 500 200)"

section "POST /calculator.asmx Multiply"

# shellcheck disable=SC2059
soap_req "Multiply(3,5)=15"    200 "Multiply" "$(printf "$MUL_ENVELOPE" 3  5)"
# shellcheck disable=SC2059
soap_req "Multiply(10,20)=200" 200 "Multiply" "$(printf "$MUL_ENVELOPE" 10 20)"

section "POST /calculator.asmx Divide"

# shellcheck disable=SC2059
soap_req "Divide(75,3)=25"   200 "Divide" "$(printf "$DIV_ENVELOPE" 75  3)"
# shellcheck disable=SC2059
soap_req "Divide(100,4)=25"  200 "Divide" "$(printf "$DIV_ENVELOPE" 100 4)"

# ── Summary ───────────────────────────────────────────────────────────────────

total=$(( PASS + FAIL ))
echo ""
echo -e "${BOLD}────────────────────────────────${RESET}"
echo -e "  Total:   ${total}"
echo -e "  ${GREEN}Passed:  ${PASS}${RESET}"
if (( FAIL > 0 )); then
  echo -e "  ${RED}Failed:  ${FAIL}${RESET}"
else
  echo -e "  Failed:  0"
fi
echo -e "${BOLD}────────────────────────────────${RESET}\n"

(( FAIL == 0 ))   # exit 0 on all-pass, exit 1 on any failure
