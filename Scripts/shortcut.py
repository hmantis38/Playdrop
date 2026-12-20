"""Generate Playdrop Care. Sign on a Mac with Apple's shortcuts CLI."""
import argparse
import plistlib
from pathlib import Path
import re
import subprocess
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[1]
VPN = 'com.jkcoxson.LocalDevVPN'


def workflow(team='', playdrop='', sidestore=''):
    if team and not re.fullmatch('[A-Z0-9]{10}', team):
        raise ValueError('Use the 10-character signing team ID from Playdrop Settings.')
    suffix = '.' + team if team else ''
    sidestore = sidestore or 'com.SideStore.SideStore' + suffix
    playdrop = playdrop or 'app.playdrop.offline' + suffix
    for bundle in (playdrop, sidestore):
        if not re.fullmatch(r'[A-Za-z0-9.-]{3,220}', bundle):
            raise ValueError('Invalid bundle identifier')
    actions = []

    def action(identifier, **params):
        uid = str(uuid.uuid4()).upper()
        actions.append(dict(WFWorkflowActionIdentifier=identifier,
                            WFWorkflowActionParameters=dict(UUID=uid, **params)))
        return uid

    def intent(bundle, name, key, owner=team, **params):
        descriptor = dict(BundleIdentifier=bundle, Name=name, AppIntentIdentifier=key)
        if owner:
            descriptor['TeamIdentifier'] = owner
        return action(bundle + '.' + key, AppIntentDescriptor=descriptor, ShowWhenRun=False, **params)

    def vpn(operation):
        intent(VPN, 'LocalDevVPN', operation + 'LocalDevVPNIntent', '42Q7QX86GV')

    def note(message):
        action('is.workflow.actions.comment', WFCommentActionText=message)

    note('Use on Wi-Fi. The next steps start LocalDevVPN, wait, then run SideStore → Refresh All Apps. Replace any unknown action with the named action on this iPhone.')
    vpn('Start')
    action('is.workflow.actions.delay', WFDelayTime=5.0)
    intent(sidestore, 'SideStore', 'RefreshAllAppsIntent')
    note('Playdrop → Prepare Playdrop Update returns one verified IPA only for an app update. If you replace this action, select its result in both If and Install IPA below.')
    update = intent(playdrop, 'Playdrop', 'PreparePlaydropUpdate', CustomOutputName='Playdrop IPA')
    result = dict(WFSerializationType='WFTextTokenAttachment',
                  Value=dict(Type='ActionOutput', OutputUUID=update, OutputName='Playdrop IPA'))
    group = str(uuid.uuid4()).upper()
    action('is.workflow.actions.conditional', WFControlFlowMode=0, GroupingIdentifier=group,
           WFCondition=100, WFInput=dict(Type='Variable', Variable=result))
    note('SideStore → Install IPA. Set IPA File to the result of Prepare Playdrop Update.')
    intent(sidestore, 'SideStore', 'InstallIPAIntent', ipaFile=result)
    action('is.workflow.actions.conditional', WFControlFlowMode=2, GroupingIdentifier=group)
    vpn('Stop')
    return dict(WFWorkflowActions=actions, WFWorkflowIcon=dict(WFWorkflowIconStartColor=4282601983,
                WFWorkflowIconGlyphNumber=59511), WFWorkflowImportQuestions=[], WFWorkflowTypes=[],
                WFWorkflowInputContentItemClasses=[], WFWorkflowOutputContentItemClasses=[],
                WFWorkflowMinimumClientVersion=1113, WFWorkflowMinimumClientVersionString='1113',
                WFWorkflowClientVersion='2605')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--team', default='')
    parser.add_argument('--playdrop', default='')
    parser.add_argument('--sidestore', default='')
    args = parser.parse_args()
    payload = workflow(**vars(args))
    private = any(vars(args).values())
    location = ROOT / ('.build/personal' if private else '.build/share')
    location.mkdir(parents=True, exist_ok=True)
    src = location / 'Playdrop Care.shortcut'
    src.write_bytes(plistlib.dumps(payload, fmt=plistlib.FMT_BINARY))
    dest = ROOT / ('dist/Personal' if private else 'Shortcuts') / src.name
    dest.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        output = Path(tmp) / src.name
        subprocess.run(['shortcuts', 'sign', '--mode', 'anyone', '--input', str(src),
                        '--output', str(output)], check=True)
        dest.write_bytes(output.read_bytes())
    print(dest)
