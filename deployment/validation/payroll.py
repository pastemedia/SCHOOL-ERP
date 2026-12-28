"""Generate an independent INR reconciliation register from approved wage bases."""
import argparse
import csv
from datetime import date
from decimal import Decimal, ROUND_HALF_UP, ROUND_CEILING
import json
from pathlib import Path
import re


def amount(value):
    if not isinstance(value, str) or not re.fullmatch(r'[0-9]{1,10}(?:\.[0-9]{1,4})?', value):
        raise ValueError('Expected unsigned decimal string')
    return Decimal(value)


def money(value):
    n = amount(value)
    if n != n.quantize(Decimal('.01')):
        raise ValueError('Fractional paise')
    return n


def month(value):
    return date.fromisoformat(value + '-01')


def calculate(policy, period, employees):
    if (policy['state'] != 'Manipur' or not policy['approval'].strip() or
            not month(policy['from']) <= month(period) <= month(policy['through'])):
        raise ValueError('Check jurisdiction, approval and effective dates')
    rules = policy['rules']
    if not rules:
        raise ValueError('Missing deduction rules')
    seen = {'gross', 'net'}
    for rule in rules:
        name = rule['name']
        if not re.fullmatch(r'[A-Za-z][ A-Za-z0-9_-]{0,49}', name) or name.casefold() in seen:
            raise ValueError('Duplicate or invalid deduction')
        seen.add(name.casefold())
        if rule['kind'] == 'percentage':
            if amount(rule['rate']) > 100 or rule['round'] not in ('up', 'nearest'):
                raise ValueError('Invalid rate or rounding')
            if rule['ceiling'] is not None:
                money(rule['ceiling'])
        elif rule['kind'] == 'slabs':
            # Inclusive lower limits, starting at zero. Use the approved taxable base.
            limits = [money(lower) for lower, tax in rule['bands']]
            if not limits or limits[0] or limits != sorted(set(limits)):
                raise ValueError('Slabs must increase from zero')
            for _, tax in rule['bands']:
                money(tax)
        elif rule['kind'] != 'approved':
            raise ValueError('Unsupported deduction')
    output = []
    codes = set()
    for row in employees:
        code = row['code']
        if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]{0,63}', code) or code.upper() in codes:
            raise ValueError('Duplicate or invalid employee code')
        if row['period'] != period:
            raise ValueError('Mixed pay periods')
        codes.add(code.upper())
        gross = money(row['gross'])
        net = gross
        output.append((code+'/GROSS', gross))
        for rule in rules:
            name = rule['name']
            if row[name] == 'NA':
                continue
            basis = money(row[name])
            if rule['kind'] == 'percentage':
                if rule['ceiling'] is not None:
                    basis = min(basis, money(rule['ceiling']))
                mode = ROUND_CEILING if rule['round'] == 'up' else ROUND_HALF_UP
                deduction = (basis * amount(rule['rate']) / 100).quantize(Decimal('1'), rounding=mode)
            elif rule['kind'] == 'slabs':
                deduction = next(money(tax) for lower, tax in reversed(rule['bands'])
                                 if basis >= money(lower))
            else:
                deduction = basis
            output.append((code+'/'+name, deduction))
            net -= deduction
        if net < 0:
            raise ValueError('Negative net pay')
        output.append((code+'/NET', net))
    if not codes or len(output) > 5000:
        raise ValueError('Check register size')
    return ''.join(f'{key}\t{value:.2f}\n' for key, value in output)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('policy', type=Path)
    parser.add_argument('period')
    parser.add_argument('employees', type=Path)
    args = parser.parse_args()
    policy = json.loads(args.policy.read_text(encoding='utf-8'))
    with args.employees.open(encoding='utf-8-sig', newline='') as source:
        reader = csv.DictReader(source)
        fields = ['period', 'code', 'gross'] + [r['name'] for r in policy['rules']]
        if reader.fieldnames != fields:
            parser.error('Expected columns ' + ','.join(fields))
        rows = list(reader)
        if any(None in row for row in rows):
            parser.error('Unexpected extra columns')
        print(calculate(policy, args.period, rows), end='')
