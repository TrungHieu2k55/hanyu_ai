"""Register the practice paper endpoints in the runtime OpenAPI contract."""
from copy import deepcopy


def register(contract):
    paths = contract["paths"]
    base = paths["/v1/exams/review"]["post"]

    def obj(**fields):
        return {"type":"object", "properties":fields, "required":list(fields), "additionalProperties":False}

    def text(n):
        return {"type":"string", "maxLength":n}

    def array(items, limit=None):
        spec = {"type":"array", "items":items}
        if limit is not None:
            spec["maxItems"] = limit
        return spec

    uid = {"type":"string","format":"uuid"}
    common = dict(title=text(160), level={"type":"integer","minimum":1,"maximum":6},
                  quick={"type":"boolean"})
    item = dict(skill={"type":"integer"}, part={"type":"integer"}, passage=text(6000),
                prompt=text(2200), options=array(text(1200),4), minimum={"type":"integer"})
    full = array(obj(**item, key=text(1200)),82)
    revision = {"type":"integer","minimum":1}
    meta = dict(**common, id=uid, revision=revision, status={"enum":["draft","published","withdrawn"]})
    listing = obj(papers=array(obj(**meta)))

    def add(path, name, output, body=None):
        operation = deepcopy(base)
        operation.update(operationId=name, summary=name)
        operation["x-access"] = "admin" if name.startswith("admin") else "learner"
        if body:
            operation["requestBody"]["content"]["application/json"]["schema"] = body
        else:
            del operation["requestBody"]
            operation["parameters"] = []
            if "{paper}" in path:
                operation["parameters"].append({"name":"paper", "in":"path", "required":True, "schema":uid})
        responses = operation["responses"]
        responses["200"]["content"]["application/json"]["schema"] = output
        for code in ("404", "409"):
            responses.setdefault(code, deepcopy(responses["422"]))
            responses[code]["description"] = code
        paths.setdefault("/v1/"+path, {})["post" if body else "get"] = operation

    add("admin/hsk-papers","adminHskList",listing)
    add("admin/hsk-papers/{paper}","adminHskRead",obj(**meta,items=full))
    add("admin/hsk-papers","adminHskCreate",obj(**meta),obj(**common,items=full))
    add("admin/hsk-papers/status","adminHskStatus",obj(**meta),
        obj(id=uid,revision=revision,status={"enum":["published","withdrawn"]}))
    add("hsk-papers","hskList",listing)
    add("hsk-papers/start","hskStart",obj(**meta,items=array(obj(**item),82),ticket=uid),obj(id=uid))
    add("hsk-papers/submit","hskSubmit",obj(**meta,keys=array(text(1200),82)),
        obj(ticket=uid,answers=array(text(3000),82)))

    positive = {"type":"integer","minimum":0,"maximum":9007199254740991}
    def mapping(value):
        return {"type":"object","maxProperties":82,
                "propertyNames":{"pattern":"^[0-9]{1,2}$"},"additionalProperties":value}
    attempt = obj(level=common["level"], quick=common["quick"], start=positive,
                  seed=positive, answers=array(text(3000),82), index=positive, stage=positive,
                  early=positive, end={"type":["integer","null"]},
                  marks=mapping({"type":"integer","minimum":0,"maximum":100}),
                  feedback=mapping(text(3000)))
    attempt["properties"].update(ticket=uid, submitKey=uid, snapshot=full,
                                 paperTitle=text(160), score={"type":["integer","null"]})
    attempt["dependentRequired"]={"ticket":["submitKey","snapshot","paperTitle"]}
    entry = obj(attempt_id={"type":"string","minLength":1,"maxLength":96},
                changed_ms=positive,state={"oneOf":[attempt,obj(discarded={"const":True})]})
    add("hsk-progress","hskProgress",obj(attempts=array(entry)))
    add("hsk-progress","hskSave",entry,entry)
