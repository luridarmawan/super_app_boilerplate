import 'package:flutter_test/flutter_test.dart';
import 'package:super_app/modules/odoo_viewer/py_expr.dart';

void main() {
  test('conditions from real Odoo views', () {
    final company = {'is_company': true, 'type': 'contact', 'parent_id': false, 'active': true};
    final person = {
      'is_company': false,
      'type': 'invoice',
      'parent_id': {'id': 9, 'display_name': 'PT Maju'},
      'supplier_invoice_count': 0,
      'state': 'sale',
      'company_name': false,
    };
    bool cond(String source, Map<String, dynamic> env) => pyCondition(source, env, onError: false);

    expect(cond('not is_company', company), isFalse);
    expect(cond('is_company', person), isFalse);
    expect(cond("type == 'contact'", company), isTrue);
    expect(cond('supplier_invoice_count == 0', person), isTrue);
    expect(cond("state in ['cancel', 'sale']", person), isTrue);
    expect(cond("state not in ('draft', 'sent')", person), isTrue);
    expect(cond('active', company), isTrue);
    // Seperti di Python: kolom kosong (False) tidak sama dengan string kosong.
    expect(cond("((is_company and not parent_id) or company_name) and company_name != ''", company), isTrue);
    expect(cond("((is_company and not parent_id) or company_name) and company_name != ''", person), isFalse);
    expect(cond('parent_id', person), isTrue);
    // Many2one dibandingkan lewat id-nya; kolom kosong sama dengan False.
    expect(cond('parent_id == 9', person), isTrue);
    expect(cond('parent_id == False', company), isTrue);
    expect(cond('on_time_rate < 0', person), isFalse);
    expect(cond('1', person), isTrue);
    expect(cond('True', person), isTrue);
    expect(cond('parent.state == "sale"', {'parent': {'state': 'sale'}}), isTrue);
    // Nama yang tidak dikenal bernilai kosong.
    expect(cond('unknown_field', person), isFalse);
  });

  test('domains and contexts are read as data', () {
    expect(pyEval("[('is_company', '=', True), ('user_id', '=', uid)]", {'uid': 7}), [
      ['is_company', '=', true],
      ['user_id', '=', 7],
    ]);
    expect(pyEval("['|', ('state', 'in', ('draft', 'sent')), ('amount', '>=', -1.5)]"), [
      '|',
      ['state', 'in', ['draft', 'sent']],
      ['amount', '>=', -1.5],
    ]);
    expect(pyEval("{'search_default_sales' : 1, 'default_is_company': True}"), {
      'search_default_sales': 1,
      'default_is_company': true,
    });
    expect(pyEval('[]'), isEmpty);
    expect(pyEval('(1)'), 1);
    expect(pyEval('(1,)'), [1]);
    expect(pyEval('allowed_company_ids[0]', {'allowed_company_ids': [4, 5]}), 4);
    expect(pyEval('ids[-1]', {'ids': [4, 5]}), 5);
    expect(() => pyEval('ids[3]', {'ids': [4]}), throwsA(isA<PyExprError>()));
    expect(pyEval(r"'it\'s'"), "it's");
  });

  test('unsupported expressions throw, and conditions fall back', () {
    expect(() => pyEval("[('date', '>=', context_today())]"), throwsA(isA<PyExprError>()));
    expect(() => pyEval('datetime.date.today().strftime("%Y")'), throwsA(isA<PyExprError>()));
    expect(() => pyEval('a +'), throwsA(isA<PyExprError>()));
    expect(() => pyEval("'open"), throwsA(isA<PyExprError>()));
    expect(pyCondition('context.get("x")', const {}, onError: true), isTrue);
    expect(pyCondition('context.get("x")', const {}, onError: false), isFalse);
  });
}
