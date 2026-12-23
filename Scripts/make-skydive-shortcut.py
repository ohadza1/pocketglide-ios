"""Build the shared Siri and Action Button shortcut for this local signing identity."""
import plistlib
from pathlib import Path
import subprocess
import uuid

root = Path(__file__).resolve().parent.parent
config = {}
for line in (root / "Config/Local.xcconfig").read_text().splitlines():
    name, _, value = line.partition("=")
    config[name.strip()] = value.strip()
bundle = config["PROBE_BUNDLE_ID"]
team = config["PROBE_TEAM"]
out = root / ".build"
out.mkdir(exist_ok=True)
actions = []


def identifier():
    return str(uuid.uuid4()).upper()


def action(name, **params):
    params["UUID"] = identifier()
    actions.append(dict(WFWorkflowActionIdentifier=name, WFWorkflowActionParameters=params))
    return params["UUID"]


def skydive(intent):
    return action(bundle + "." + intent, AppIntentDescriptor=dict(
        AppIntentIdentifier=intent, BundleIdentifier=bundle, Name="PocketGlide", TeamIdentifier=team))


# An explicit text comparison keeps all settings changes out of the default path.
result = skydive("StartAutomaticSkydiveIntent")
group = identifier()
condition = "is.workflow.actions.conditional"
data = "is.workflow.actions.cellulardata.set"
output = dict(WFSerializationType="WFTextTokenAttachment", Value=dict(
    Type="ActionOutput", OutputUUID=result, OutputName="Result"))
action(condition, GroupingIdentifier=group, WFControlFlowMode=0, WFCondition=4,
       WFInput=dict(Type="Variable", Variable=output), WFConditionalActionString="Retry")
action(data, OnValue=False)
skydive("RetrySkydiveControlsIntent")
action(data, OnValue=True)
skydive("FinishAutomaticSkydiveIntent")
action(condition, GroupingIdentifier=group, WFControlFlowMode=2)
# Discard the If result on both paths, including any pass-through values.
action("is.workflow.actions.nothing")

name = "Start Voice Control"
workflow = dict(WFWorkflowName=name, WFWorkflowActions=actions,
                WFWorkflowTypes=[], WFWorkflowImportQuestions=[],
                WFWorkflowIcon=dict(WFWorkflowIconStartColor=4282601983,
                                    WFWorkflowIconGlyphNumber=61440))
source = out / "skydive-auto-unsigned.shortcut"
signed = root / f"Config/Shortcuts/{name}.shortcut"
source.write_bytes(plistlib.dumps(workflow, fmt=plistlib.FMT_BINARY))
subprocess.run(["shortcuts", "sign", "--mode", "anyone", "--input", source, "--output", signed], check=True)
print(signed)
