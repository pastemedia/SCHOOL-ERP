"""Translate manifest sequencing into the runtime's activity tree."""
import math


def boolean(value):
    if value not in ('true', 'false', '1', '0'):
        raise ValueError('Invalid sequencing flag')
    return value in ('true', '1')


def number(value):
    n = float(value)
    if not math.isfinite(n):
        raise ValueError('Invalid sequencing number')
    return n


def rules(node, rollup=False):
    prefix = 'rollup' if rollup else 'rule'
    conditions = node.find('{*}' + prefix + 'Conditions')
    result = dict(action=node.find('{*}' + prefix + 'Action').attrib['action'],
                  conditionCombination=conditions.get('conditionCombination', 'all'),
                  conditions=[])
    for child in conditions.findall('{*}' + prefix + 'Condition'):
        condition = {'condition': child.attrib['condition']}
        for key in ('operator', 'referencedObjective'):
            if key in child.attrib:
                condition[key] = child.get(key)
        if 'measureThreshold' in child.attrib:
            condition['parameters'] = {'measureThreshold': number(child.get('measureThreshold'))}
        result['conditions'].append(condition)
    if rollup:
        result['consideration'] = node.get('childActivitySet', 'all')
        for key in ('minimumCount', 'minimumPercent'):
            if key in node.attrib:
                result[key] = number(node.get(key))
    return result


def activity_tree(org):
    seen = set()

    def visit(item):
        identifier = item.attrib['identifier']
        if not identifier or identifier in seen or identifier in ('__proto__', 'constructor', 'prototype'):
            raise ValueError('Invalid or duplicate activity identifier')
        seen.add(identifier)
        activity = dict(id=identifier, title=item.findtext('{*}title', identifier),
                        isVisible=boolean(item.get('isvisible', 'true')))
        children = [visit(child) for child in item.findall('{*}item')]
        if children:
            activity['children'] = children
        seq = item.find('{*}sequencing')
        if seq is None:
            return activity
        if seq.get('IDRef'):
            raise ValueError('Resolve sequencing collection references before importing')
        for group in seq.findall('{*}objectives'):
            for node in group:
                primary = node.tag.split('}')[-1] == 'primaryObjective'
                objective = dict(objectiveID=node.get('objectiveID', identifier+'.primary'),
                                 isPrimary=primary, mapInfo=[],
                                 satisfiedByMeasure=boolean(node.get('satisfiedByMeasure', 'false')))
                threshold = node.findtext('{*}minNormalizedMeasure')
                if threshold is not None:
                    objective['minNormalizedMeasure'] = number(threshold)
                for mapping in node.findall('{*}mapInfo'):
                    info = dict(targetObjectiveID=mapping.attrib['targetObjectiveID'])
                    for flag in ('readSatisfiedStatus', 'readNormalizedMeasure',
                                 'writeSatisfiedStatus', 'writeNormalizedMeasure'):
                        if flag in mapping.attrib:
                            info[flag] = boolean(mapping.get(flag))
                    objective['mapInfo'].append(info)
                if primary:
                    activity['primaryObjective'] = objective
                else:
                    activity.setdefault('objectives', []).append(objective)
        controls = {}
        for mode in seq.findall('{*}controlMode'):
            for key in ('choice', 'choiceExit', 'flow', 'forwardOnly',
                        'useCurrentAttemptObjectiveInfo', 'useCurrentAttemptProgressInfo'):
                if key in mode.attrib:
                    controls[key] = boolean(mode.get(key))
        for limit in seq.findall('{*}limitConditions'):
            if 'attemptLimit' in limit.attrib:
                activity['attemptLimit'] = int(limit.get('attemptLimit'))
        for group in seq.findall('{*}sequencingRules'):
            compiled = {}
            for name in ('preConditionRule', 'postConditionRule', 'exitConditionRule'):
                compiled[name+'s'] = [rules(rule) for rule in group.findall('{*}'+name)]
            activity['sequencingRules'] = compiled
        for group in seq.findall('{*}rollupRules'):
            for key in ('rollupObjectiveSatisfied', 'rollupProgressCompletion'):
                if key in group.attrib:
                    controls[key] = boolean(group.get(key))
            if 'objectiveMeasureWeight' in group.attrib:
                controls['objectiveMeasureWeight'] = number(group.get('objectiveMeasureWeight'))
            activity['rollupRules'] = dict(rules=[rules(node, True)
                                                 for node in group.findall('{*}rollupRule')])
        activity['sequencingControls'] = controls
        return activity
    return visit(org)
