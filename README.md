# WireMock OSS — Proxy Recording Demo

Demonstrates WireMock OSS/standalone as both a **recording proxy** and a **mock API**
against two services:


| Service        | Protocol | Format     | Target                                                  |
| -------------- | -------- | ---------- | ------------------------------------------------------- |
| PetStore V3    | REST     | JSON / XML | local Docker container — `http://localhost:9090/api/v3` |
| DNE Calculator | SOAP 1.1 | XML        | `http://www.dneonline.com/calculator.asmx`              |


> The public PetStore sandbox at `petstore3.swagger.io` is unreliable and returns
> HTTP 500 across most endpoints.  The demo uses a local Docker container instead
> so the recording phase always produces clean, usable stubs.
>
> The DNE Calculator stubs are recorded from the live service at
> `www.dneonline.com` during Phase 1, following the same process as PetStore.

---

## Prerequisites


| Requirement             | Version | Check            |
| ----------------------- | ------- | ---------------- |
| Java                    | 11+     | `java -version`  |
| curl                    | any     | `curl --version` |
| Docker                  | any     | `docker info`    |
| WireMock standalone JAR | 3.x     | see below        |


### Download WireMock Standalone

```bash
curl -Lo wiremock-standalone.jar \
  https://repo1.maven.org/maven2/org/wiremock/wiremock-standalone/3.10.0/wiremock-standalone-3.10.0.jar
```

---

## Phase 0 — Start the Local PetStore API

Run the official PetStore V3 container on port **9090**:

```bash
docker run -d --name petstore3 --platform linux/amd64 -p 9090:8080 swaggerapi/petstore3:unstable
```

Verify it is healthy:

```bash
curl -s -o /dev/null -w "%{http_code}" \
  "http://localhost:9090/api/v3/pet/findByStatus?status=available"
# → 200
```

Verify the REST portion of the request suite passes against it:

```bash
./requests.sh http://localhost:9090/api/v3 http://localhost:8090
# → 23/31 PASS  (REST only — Calculator WireMock is not yet running)
```

Leave the container running for the recording phase.  Stop it when the demo is
complete:

```bash
docker stop petstore3 && docker rm petstore3
```

---

## Directory layout

Each mock API has its own root directory.  WireMock OSS is started separately
for each one so that their configuration sets never overlap.

```
wiremock_oss_basic_demo/
├── petstore/
│   └── mappings/          ← PetStore stub JSONs (recorded from Docker container)
├── calculator/
│   └── mappings/          ← SOAP Calculator stub JSONs (recorded from live service)
├── requests.sh            ← Traffic generator: targets both WireMock instances
├── wiremock-standalone.jar
├── requirements.md
└── README.md
```


| Path                      | Purpose                                                                     |
| ------------------------- | --------------------------------------------------------------------------- |
| `requests.sh`             | REST + SOAP traffic generator — accepts separate URLs for each service      |
| `wiremock-standalone.jar` | WireMock OSS JAR (you provide — one JAR, two processes)                     |
| `petstore/mappings/`      | PetStore stub JSON files, created during recording                          |
| `calculator/mappings/`    | SOAP Calculator stub JSON files, created during recording                   |
| `petstore/__files/`       | PetStore captured response bodies — created by recording (stays empty here) |


---

## Phase 1 — Record from the Live Services

Each service is recorded into its own root directory using a separate WireMock
OSS process.  Run the steps below in separate terminal windows.

### Why use the Admin API instead of `--record-mappings`

The `--record-mappings` CLI flag externalises every response body to a separate
file in `__files/` and stores only a `bodyFileName` reference in the mapping JSON.
Using the Admin API recording endpoint instead lets you raise the body-extraction
threshold so that all response bodies are inlined directly in the mapping JSON —
`__files/` stays empty and every stub is fully self-contained.

---

### PetStore (REST) — record into `./petstore`

**Step 1 — Start WireMock as a proxy on port 8080:**

```bash
java -jar wiremock-standalone.jar \
  --port 8080 \
  --proxy-all http://localhost:9090/api/v3 \
  --root-dir ./petstore
```

**Step 2 — Start recording (second terminal):**

```bash
curl -s -X POST http://localhost:8080/__admin/recordings/start \
  -H "Content-Type: application/json" \
  -d '{
    "targetBaseUrl": "http://localhost:9090/api/v3",
    "extractBodyCriteria": {
      "textSizeThreshold": "100Mb",
      "binarySizeThreshold": "0"
    },
    "persist": true,
    "repeatsAsScenarios": false
  }'
```

**Step 3 — Generate REST traffic:**

```bash
./requests.sh http://localhost:8080 http://localhost:8090
```

(Only the PetStore section executes successfully here — the Calculator
WireMock is not yet running, so SOAP requests will fail.  That is expected.)

**Step 4 — Stop recording:**

```bash
curl -s -X POST http://localhost:8080/__admin/recordings/stop
```

Stop WireMock (`Ctrl-C`). Inspect `./petstore/mappings/` — each recorded
exchange is a fully self-contained JSON stub file with the response body
inlined.  `petstore/__files/` remains empty.

---

### DNE Calculator (SOAP) — record into `./calculator`

**Step 1 — Start a second WireMock instance on port 8090:**

```bash
java -jar wiremock-standalone.jar \
  --port 8090 \
  --proxy-all http://www.dneonline.com \
  --root-dir ./calculator
```

**Step 2 — Start recording:**

```bash
curl -s -X POST http://localhost:8090/__admin/recordings/start \
  -H "Content-Type: application/json" \
  -d '{
    "targetBaseUrl": "http://www.dneonline.com",
    "extractBodyCriteria": {
      "textSizeThreshold": "100Mb",
      "binarySizeThreshold": "0"
    },
    "persist": true,
    "repeatsAsScenarios": false
  }'
```

**Step 3 — Generate SOAP traffic:**

```bash
./requests.sh http://localhost:9090/api/v3 http://localhost:8090
```

(Only the SOAP section targets port 8090 here — adjust as needed.)

**Step 4 — Stop recording:**

```bash
curl -s -X POST http://localhost:8090/__admin/recordings/stop
```

Stop this WireMock instance (`Ctrl-C`). Inspect `./calculator/mappings/` — each
recorded SOAP exchange is a fully self-contained JSON stub file with the
response body inlined.

---

## Phase 2 — Test the Mock APIs (Static Stubs)

Start **two separate WireMock processes** in standalone playback mode — one per
mock API.  Each reads only its own root directory.

**Terminal 1 — PetStore mock (port 8080):**

```bash
java -jar wiremock-standalone.jar \
  --port 8080 \
  --root-dir ./petstore
```

**Terminal 2 — Calculator mock (port 8090):**

```bash
java -jar wiremock-standalone.jar \
  --port 8090 \
  --root-dir ./calculator
```

Run the traffic generator against both instances:

```bash
./requests.sh http://localhost:8080 http://localhost:8090
# → 31/31 PASS
```

Both sets of stubs were recorded in Phase 1 and are loaded automatically by
their respective WireMock instances.  Every request should return HTTP 2xx.

Stop both WireMock processes (`Ctrl-C` in each terminal).

---

> ### Operational friction — OSS vs WireMock Cloud
>
> With WireMock OSS you must **start, configure, and operate one JVM process
> per mock API** for the lifetime of the project:
>
> - Two separate `--root-dir` trees to keep in sync across environments
> - Two separate Admin API recording sessions to manage
> - Two separate JVM heap / thread-pool settings to tune and monitor
> - Two separate log streams to tail when something goes wrong
> - Port conflicts must be resolved manually when running locally alongside
> other services
> - Horizontal scaling (Phase 4) must be applied independently to each instance
>
> **WireMock Cloud** removes this friction: all mock APIs live in a single
> managed service, started on demand, accessible via a shared URL, and governed
> through one UI or API — no JVM management required.

---

## Phase 3 — Dynamic Response Templating

Static stubs replay a fixed, pre-recorded response body.  With WireMock's
[Handlebars response templating](https://wiremock.org/docs/response-templating/)
the response body is constructed at runtime from values in the incoming
request — path segments, query parameters, or JSON body fields.

### Converting stubs — worked examples

Open the relevant file in `./petstore/mappings/` or `./calculator/mappings/`
and apply the changes shown below.
The key changes in each example are:

1. Replace the exact URL matcher with a **pattern** so one stub handles any
  value for that parameter.
2. Replace the static response body with a **Handlebars template** that
  reads the value from the request and echoes it back.

---

#### Example A — GET /pet/{petId}  (path parameter)

WireMock recorded one stub per pet ID (`/pet/10001`, `/pet/10002`, …).
Merge them into a single dynamic stub that handles any numeric ID.

**Before** (recorded static stub):

```json
{
  "request": {
    "method": "GET",
    "url": "/pet/10001"
  },
  "response": {
    "status": 200,
    "headers": { "Content-Type": "application/json" },
    "body": "{\"id\":10001,\"name\":\"Buddy\",\"status\":\"available\"}"
  }
}
```

**After** (dynamic stub):

```json
{
  "request": {
    "method": "GET",
    "urlPathPattern": "/pet/([0-9]+)"
  },
  "response": {
    "status": 200,
    "headers": { "Content-Type": "application/json" },
    "jsonBody": {
      "id": "{{request.pathSegments.[1]}}",
      "name": "Pet {{request.pathSegments.[1]}}",
      "photoUrls": [],
      "status": "available"
    }
  }
}
```

Delete the duplicate `/pet/10002` and `/pet/10003` stub files — this one
stub now handles all of them.

---

#### Example B — GET /pet/findByStatus  (query parameter)

WireMock recorded three stubs, one per status value.
Merge them into one stub that echoes the `status` query parameter in its
response filter hint.

**Before** (three separate recorded stubs):

```json
{
  "request": {
    "method": "GET",
    "url": "/pet/findByStatus?status=available"
  },
  "response": { ... }
}
```

**After** (single dynamic stub):

```json
{
  "request": {
    "method": "GET",
    "urlPath": "/pet/findByStatus",
    "queryParameters": {
      "status": { "matches": "available|pending|sold" }
    }
  },
  "response": {
    "status": 200,
    "headers": { "Content-Type": "application/json" },
    "body": "[{\"id\":1,\"name\":\"Pet for status {{request.query.status}}\",\"status\":\"{{request.query.status}}\",\"photoUrls\":[]}]"
  }
}
```

---

#### Example C — POST /pet  (request body elements)

The recorded stub matched on the exact request body that was sent during
recording.  Convert it to extract fields from any incoming JSON body using
`jsonPath`.

**Before** (recorded stub with exact body matcher):

```json
{
  "request": {
    "method": "POST",
    "url": "/pet",
    "bodyPatterns": [
      { "equalToJson": "{\"id\":10001,\"name\":\"Buddy\",...}" }
    ]
  },
  "response": {
    "status": 200,
    "body": "{\"id\":10001,\"name\":\"Buddy\",\"status\":\"available\"}"
  }
}
```

**After** (dynamic stub — body patterns removed, template echoes request fields):

```json
{
  "request": {
    "method": "POST",
    "url": "/pet"
  },
  "response": {
    "status": 200,
    "headers": { "Content-Type": "application/json" },
    "body": "{\"id\":{{jsonPath request.body '$.id'}},\"name\":\"{{jsonPath request.body '$.name'}}\",\"status\":\"{{jsonPath request.body '$.status'}}\",\"photoUrls\":[]}"
  }
}
```

---

#### Example E — POST /calculator.asmx  (SOAP body element matching via XPath)

The recorded SOAP stubs match on the exact request body captured during
recording.  Convert any of them to a dynamic stub that matches any operand
values and echoes them back from the request body at runtime.

**Before** (static stub, matches exact operand values):

```json
{
  "id" : "7f47d4ac-abc4-4437-b467-67db802e3567",
  "name" : "calculator.asmx",
  "request" : {
    "url" : "/calculator.asmx",
    "method" : "POST",
    "bodyPatterns" : [ {
      "equalToXml" : "<?xml version=\"1.0\" encoding=\"utf-8\"?><soap:Envelope xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" xmlns:xsd=\"http://www.w3.org/2001/XMLSchema\" xmlns:soap=\"http://schemas.xmlsoap.org/soap/envelope/\"><soap:Body><Add xmlns=\"http://tempuri.org/\"><intA>10</intA><intB>5</intB></Add></soap:Body></soap:Envelope>"
    } ]
  },
  "response" : {
    "status" : 200,
    "body" : "<?xml version=\"1.0\" encoding=\"utf-8\"?><soap:Envelope xmlns:soap=\"http://schemas.xmlsoap.org/soap/envelope/\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" xmlns:xsd=\"http://www.w3.org/2001/XMLSchema\"><soap:Body><AddResponse xmlns=\"http://tempuri.org/\"><AddResult>15</AddResult></AddResponse></soap:Body></soap:Envelope>",
    "headers" : {
      "Server" : "Microsoft-IIS/10.0",
      "Cache-Control" : "private, max-age=0",
      "X-AspNet-Version" : "2.0.50727",
      "X-Powered-By-Plesk" : "PleskWin",
      "Date" : "Mon, 22 Jun 2026 19:14:00 GMT",
      "X-Powered-By" : "ASP.NET",
      "Content-Type" : "text/xml; charset=utf-8"
    }
  },
  "uuid" : "7f47d4ac-abc4-4437-b467-67db802e3567",
  "persistent" : true,
  "insertionIndex" : 9
}
```

**After** (dynamic stub — XPath body patterns removed, template reads operands
from any Add request and echoes them into the response):

```json
{
  "request": {
    "url": "/calculator.asmx",
    "method": "POST",
    "headers": { "Content-Type": { "contains": "text/xml" } },
    "bodyPatterns": [
      { "matchesXPath": "//*[local-name()='Add']" }
    ]
  },
  "response": {
    "status": 200,
    "headers": { "Content-Type": "text/xml; charset=utf-8" },
    "body": "<?xml version=\"1.0\" encoding=\"utf-8\"?><soap:Envelope xmlns:soap=\"http://schemas.xmlsoap.org/soap/envelope/\"><soap:Body><AddResponse xmlns=\"http://tempuri.org/\"><AddResult>{{math (xPath request.body '//*[local-name()=\\\"intA\\\"]/text()') '+' (xPath request.body '//*[local-name()=\\\"intB\\\"]/text()')}}</AddResult></AddResponse></soap:Body></soap:Envelope>"
  }
}
```

> The `math` helper performs the addition at runtime: it accepts two
> sub-expressions (each wrapped in `(...)`) and an operator string (`'+'`).
> The `xPath` helper uses `local-name()` to avoid registering the
> `http://tempuri.org/` namespace.  Double quotes are used for the XPath
> string literals (`"intA"`, `"intB"`) so they do not conflict with the
> single-quote delimiters of the Handlebars helper argument — XPath 1.0
> accepts both `'` and `"` as string delimiters.  With
> `--global-response-templating` this works for every SOAP operation stub
> without any per-stub opt-in.

Delete the individual per-value stubs (`soap_calc_add_10_5-*.json`,
`soap_calc_add_100_200-*.json`) once the single dynamic stub is in place.

---

#### Example D — PUT /user/{username}  (path parameter + request body)

Combines path segment extraction with JSON body field extraction.

```json
{
  "request": {
    "method": "PUT",
    "urlPathPattern": "/user/([^/]+)"
  },
  "response": {
    "status": 200,
    "headers": { "Content-Type": "application/json" },
    "jsonBody": {
      "username": "{{request.pathSegments.[1]}}",
      "firstName": "{{jsonPath request.body '$.firstName'}}",
      "lastName":  "{{jsonPath request.body '$.lastName'}}",
      "email":     "{{jsonPath request.body '$.email'}}"
    }
  }
}
```

---

### Enable global response templating

Add `--global-response-templating` to the startup command of **each** instance
so that every stub automatically has access to the `{{request.*}}` helpers
without needing to opt-in stub-by-stub.

**Terminal 1 — PetStore (port 8080):**

```bash
java -jar wiremock-standalone.jar \
  --port 8080 \
  --root-dir ./petstore \
  --global-response-templating
```

**Terminal 2 — Calculator (port 8090):**

```bash
java -jar wiremock-standalone.jar \
  --port 8090 \
  --root-dir ./calculator \
  --global-response-templating
```

### Run the traffic generator against both dynamic mocks

```bash
./requests.sh http://localhost:8080 http://localhost:8090
```

Responses are now constructed at request time from the incoming data rather
than replayed verbatim from disk.

Stop both WireMock processes (`Ctrl-C` in each terminal).

---

## Phase 4 — Tuning WireMock OSS for ~4000 TPS

WireMock's embedded Jetty server can sustain 4000 TPS on a modern host with
the following configuration.  **Apply these settings to each instance
separately** — the PetStore and Calculator processes run independently and
must each be tuned and monitored on their own.

### Startup command (apply to each instance)

**PetStore instance (port 8080):**

```bash
java \
  -Xms1g -Xmx2g \
  -XX:+UseG1GC \
  -XX:MaxGCPauseMillis=50 \
  -server \
  -jar wiremock-standalone.jar \
  --port 8080 \
  --root-dir ./petstore \
  --global-response-templating \
  --container-threads 400 \
  --async-response-enabled true \
  --async-response-threads 100 \
  --no-request-journal
```

**Calculator instance (port 8090):**

```bash
java \
  -Xms1g -Xmx2g \
  -XX:+UseG1GC \
  -XX:MaxGCPauseMillis=50 \
  -server \
  -jar wiremock-standalone.jar \
  --port 8090 \
  --root-dir ./calculator \
  --global-response-templating \
  --container-threads 400 \
  --async-response-enabled true \
  --async-response-threads 100 \
  --no-request-journal
```

### What each option does


| Flag                                   | Purpose                                                                                                  |
| -------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| `-Xms1g -Xmx2g`                        | Pre-allocate heap; prevents GC pauses caused by heap growth at high concurrency                          |
| `-XX:+UseG1GC -XX:MaxGCPauseMillis=50` | Low-pause garbage collector; keeps tail latency predictable                                              |
| `-server`                              | Enables JIT compiler optimisations for long-running server workloads                                     |
| `--container-threads 400`              | Jetty thread pool size — handles up to 400 concurrent in-flight requests per instance                    |
| `--async-response-enabled true`        | Decouples I/O threads from response generation; improves throughput under load                           |
| `--async-response-threads 100`         | Worker threads for async response processing                                                             |
| `--no-request-journal`                 | Disables in-memory recording of every incoming request; eliminates a major memory bottleneck at high TPS |
| `--global-response-templating`         | Enables Handlebars templates on all stubs without per-stub opt-in                                        |


### OS-level tuning (Linux / macOS)

Run before starting each WireMock process to raise the open-file-descriptor
limit for the current shell session:

```bash
ulimit -n 65536
```

On Linux, make it permanent in `/etc/security/limits.conf`:

```
*  soft  nofile  65536
*  hard  nofile  65536
```

### Verify throughput

Benchmark each instance independently.  Example with [hey](https://github.com/rakyll/hey):

```bash
# PetStore
hey -n 200000 -c 200 -m GET \
  "http://localhost:8080/pet/findByStatus?status=available"

# Calculator
hey -n 200000 -c 200 -m POST \
  -H "Content-Type: text/xml; charset=utf-8" \
  -H 'SOAPAction: "http://tempuri.org/Add"' \
  -d '<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body><Add xmlns="http://tempuri.org/"><intA>10</intA><intB>5</intB></Add></soap:Body></soap:Envelope>' \
  http://localhost:8090/calculator.asmx
```

Or with [wrk](https://github.com/wg/wrk):

```bash
wrk -t 16 -c 200 -d 30s \
  "http://localhost:8080/pet/findByStatus?status=available"
```

A healthy run at 4000 TPS should show:

- P99 latency well under 100 ms
- Zero socket errors
- Zero non-2xx responses

### Scaling beyond a single JVM

If a single instance cannot sustain the target throughput, run multiple
WireMock instances on different ports and front them with a load balancer
(e.g. nginx, HAProxy, or a cloud LB).  **This scaling step must be applied
to each mock API separately** — another instance of the OSS operational
overhead described in Phase 2.

**PetStore horizontal scale example:**

```
          ┌──────────────────────────────────────┐
          │  nginx / HAProxy  (round-robin)      │
          └───────┬──────────────┬───────────────┘
                  │              │
        WireMock :8081     WireMock :8082  …
        --root-dir ./petstore  (same dir, read-only)
```

Each PetStore instance reads the same `./petstore/mappings/` directory.  Apply
the same pattern for the Calculator using `./calculator/mappings/`.