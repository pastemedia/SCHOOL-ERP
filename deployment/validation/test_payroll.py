from payroll import calculate
import unittest

# Synthetic test rates and bands. Never use this fixture for wages.
policy = dict(state='Manipur', approval='test', through='2025-03', rules=[
    dict(name='EPF', kind='percentage', rate='12', ceiling='15000', round='nearest'),
    dict(name='ESI', kind='percentage', rate='0.75', ceiling=None, round='up'),
    dict(name='PT', kind='slabs', bands=[['0', '0'], ['18000', '100']]),
    dict(name='TDS', kind='approved')], **{'from': '2024-04'})
row = dict(code='S1', period='2025-03', gross='18000', EPF='16000', ESI='17900',
           PT='18000', TDS='50.25')


class Register(unittest.TestCase):
    def test_ceiling_rounding_slab_and_net(self):
        self.assertEqual(calculate(policy, row['period'], [row]),
                         'S1/GROSS\t18000.00\nS1/EPF\t1800.00\nS1/ESI\t135.00\n'
                         'S1/PT\t100.00\nS1/TDS\t50.25\nS1/NET\t15914.75\n')

    def test_exemption_and_lower_slab(self):
        result = calculate(policy, row['period'], [dict(row, ESI='NA', PT='17999.99')])
        self.assertNotIn('ESI', result)
        self.assertIn('S1/PT\t0.00', result)

    def test_invalid_input(self):
        for rows in [[row, row], [], [dict(row, EPF='')], [dict(row, gross='10')],
                     [dict(row, TDS='1.001')], [dict(row, period='2025-02')]]:
            with self.assertRaises(ValueError):
                calculate(policy, row['period'], rows)
        with self.assertRaises(ValueError):
            calculate(policy, '2025-04', [dict(row, period='2025-04')])
