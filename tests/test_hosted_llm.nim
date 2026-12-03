## Hosted calls must reach the native sidecar without provider credentials.
include "../src/procgen/llm"

block:
  putEnv("COWORLD_LLM_ENDPOINT", "http://127.0.0.1:9100/")
  putEnv("COWORLD_LLM_MODEL", "anthropic/claude-sonnet-4.6")
  putEnv("AWS_ENDPOINT_URL_BEDROCK_RUNTIME", "http://retired.invalid")
  putEnv("ANTHROPIC_API_KEY", "local-key-must-not-be-used")
  let client = newLlmClient(GameConfig())
  for slot in 0 .. 1:
    let request = client.requestFor("rules", "private view", slot)
    doAssert request.url == "http://127.0.0.1:9100/v1/messages"
    doAssert request.headers["X-Coworld-Player-Slot"] == $slot
    let body = parseJson(request.body)
    doAssert body["model"].getStr() == "anthropic/claude-sonnet-4.6"
    doAssert not body.hasKey("anthropic_version")
    doAssert not body.hasKey("output_config")
  echo "hosted sidecar routing and seat attribution passed"

block:
  ## Haiku 5.5 (like every Claude 4.6+ model) rejects a prefilled final
  ## assistant turn with a 400; 4.5-era models keep the `{` prefill.
  putEnv("COWORLD_LLM_ENDPOINT", "http://127.0.0.1:9100/")
  putEnv("COWORLD_LLM_MODEL", "anthropic/claude-haiku-5.5")
  let modern = newLlmClient(GameConfig())
  doAssert not modern.usesJsonPrefill()
  let modernBody = parseJson(modern.requestFor("rules", "private view", 0).body)
  doAssert modernBody["model"].getStr() == "anthropic/claude-haiku-5.5"
  doAssert modernBody["messages"].len == 1
  doAssert modernBody["messages"][0]["role"].getStr() == "user"
  for key in ["temperature", "top_p", "thinking"]:
    doAssert not modernBody.hasKey(key)
  ## With no prefill sent, the reply is passed through unprefixed.
  let whole = Response(code: 200, body: $(%*{
    "stop_reason": "end_turn",
    "content": [{"type": "text", "text": "Plan: {\"moves\":\"RRD\"}"}]}))
  doAssert modern.textOf(whole, "", "http://127.0.0.1:9100") ==
    "Plan: {\"moves\":\"RRD\"}"
  putEnv("COWORLD_LLM_MODEL", "anthropic/claude-haiku-4.5")
  let legacy = newLlmClient(GameConfig())
  doAssert legacy.usesJsonPrefill()
  let legacyBody = parseJson(legacy.requestFor("rules", "private view", 0).body)
  doAssert legacyBody["messages"].len == 2
  doAssert legacyBody["messages"][1]["role"].getStr() == "assistant"
  doAssert legacyBody["messages"][1]["content"].getStr() == JsonPrefill
  delEnv("COWORLD_LLM_MODEL")
  doAssert newLlmClient(GameConfig()).model == "anthropic/claude-haiku-5.5"
  echo "prefill only on models that accept it passed"
