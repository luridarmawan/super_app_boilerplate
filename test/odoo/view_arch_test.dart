import 'package:flutter_test/flutter_test.dart';
import 'package:super_app/modules/odoo_viewer/field_format.dart';
import 'package:super_app/modules/odoo_viewer/view_arch.dart';

// Potongan dari tampilan Odoo 19 yang sebenarnya.
const _list = '''
<list string="Sales Orders" sample="1" decoration-muted="state == 'cancel'">
  <header><button string="Create Invoices" name="329" type="action"/></header>
  <field name="message_needaction" column_invisible="True"/>
  <field name="currency_id" column_invisible="True" on_change="1"/>
  <field name="name" string="Number" readonly="1" decoration-bf="1"/>
  <field name="date_order" optional="show"/>
  <field name="commitment_date" optional="hide"/>
  <field name="partner_id" readonly="1"/>
  <field name="activity_ids" widget="list_activity" optional="show"/>
  <field name="company_currency_id" column_invisible="1"/>
  <field name="amount_total" widget="monetary" optional="show"/>
  <field name="state" widget="badge" optional="hide"/>
</list>''';

const _search = '''
<search string="Search Sales Order">
  <field name="name" filter_domain="[('name', 'ilike', self)]"/>
  <filter string="My Quotations" name="my_quotation" domain="[('user_id', '=', uid)]"/>
  <separator/>
  <filter string="Sales Orders" name="sales" domain="[('state', '=', 'sale')]"/>
  <filter string="This Month" name="month" domain="[('date_order', '>=', context_today())]"/>
  <group><filter string="Customer" name="customer" context="{'group_by': 'partner_id'}"/></group>
</search>''';

const _form = '''
<form string="Partners">
  <header><button name="action_x" type="object" string="Do"/><field name="state" widget="statusbar"/></header>
  <sheet>
    <div class="oe_button_box" name="button_box">
      <button class="oe_stat_button" type="action" name="296" invisible="supplier_invoice_count == 0">
        <field string="Vendor Bills" name="supplier_invoice_count" widget="statinfo"/>
      </button>
    </div>
    <field name="image_1920" widget="contact_image"/>
    <field name="avatar_128" invisible="1"/>
    <h1>
      <field name="name" invisible="not is_company" placeholder="e.g. Lumber Inc"/>
      <field name="name" invisible="is_company" placeholder="e.g. Brandon Freeman"/>
    </h1>
    <field name="email" widget="email"/>
    <group>
      <group string="Address">
        <field name="street"/>
        <field name="country_id"/>
      </group>
      <group>
        <field name="vat" string="NPWP" invisible="not is_company"/>
        <field name="function" invisible="is_company"/>
      </group>
    </group>
    <notebook>
      <page string="Contacts" name="contact_addresses">
        <field name="child_ids" mode="kanban">
          <form><field name="child_secret"/></form>
        </field>
      </page>
      <page string="Internal Notes" invisible="type == 'delivery'">
        <field name="comment"/>
      </page>
    </notebook>
  </sheet>
  <chatter/>
</form>''';

void main() {
  test('list columns skip hidden and optional-hidden ones', () {
    final columns = parseListColumns(_list);
    expect(columns.map((c) => c.name), ['name', 'date_order', 'partner_id', 'activity_ids', 'amount_total']);
    expect(columns.first.label, 'Number');
    expect(columns.last.widget, 'monetary');
    expect(parseListColumns('not xml'), isEmpty);
  });

  test('the action domain adds search_default filters and reports what it skipped', () {
    final filters = parseSearchFilters(_search);
    expect(filters.keys, ['my_quotation', 'sales', 'month']);
    // Dipisah <separator/>: kelompok berbeda.
    expect(filters['my_quotation']!.group, isNot(filters['sales']!.group));
    expect(filters['sales']!.group, filters['month']!.group);

    // Quotations dan Orders hanya berbeda di filter bawaannya.
    expect(
      actionDomain(
        domain: null,
        context: "{'search_default_my_quotation': 1}",
        searchFilters: filters,
        env: {'uid': 7},
      ),
      [
        ['user_id', '=', 7],
      ],
    );
    expect(
      actionDomain(
        domain: "[('company_id', '=', 1)]",
        context: "{'search_default_sales' : 1, 'default_x': True, 'search_default_partner_id': 5}",
        searchFilters: filters,
        env: const {},
      ),
      [
        ['company_id', '=', 1],
        ['state', '=', 'sale'],
      ],
    );

    final skipped = <String>[];
    expect(
      actionDomain(
        domain: null,
        context: "{'search_default_month': 1, 'search_default_sales': 0}",
        searchFilters: filters,
        env: const {},
        skipped: skipped,
      ),
      isEmpty,
    );
    expect(skipped, ['filter "month"']);
  });

  test('default filters of one group are ORed, groups are ANDed', () {
    // Dari action "Invoices" Odoo 19: dua filter bawaan dalam satu kelompok.
    final filters = parseSearchFilters('''
<search>
  <filter name="out_invoice" domain="[('move_type', '=', 'out_invoice')]"/>
  <filter name="out_receipt" domain="[('move_type', '=', 'out_receipt'), ('state', '!=', 'cancel')]"/>
  <separator/>
  <filter name="posted" domain="[('state', '=', 'posted')]"/>
</search>''');
    expect(
      actionDomain(
        domain: "[('move_type', 'in', ['out_invoice', 'out_receipt'])]",
        context: "{'search_default_out_invoice': 1, 'search_default_out_receipt': 1, "
            "'search_default_posted': 1, 'default_company_id': allowed_company_ids[0]}",
        searchFilters: filters,
        env: {
          'allowed_company_ids': [1],
        },
      ),
      [
        ['move_type', 'in', ['out_invoice', 'out_receipt']],
        '|',
        ['move_type', '=', 'out_invoice'],
        '&',
        ['move_type', '=', 'out_receipt'],
        ['state', '!=', 'cancel'],
        ['state', '=', 'posted'],
      ],
    );
  });

  test('the form becomes sections, with visibility conditions kept', () {
    final layout = parseFormLayout(_form);
    expect(layout.imageField, 'image_1920');
    // Semua field dicatat untuk dibaca, termasuk yang tersembunyi dan yang di tombol statistik;
    // isi sub-tampilan relasi dan header tidak.
    expect(layout.fieldNames, containsAll(['avatar_128', 'supplier_invoice_count', 'child_ids', 'vat']));
    expect(layout.fieldNames, isNot(contains('child_secret')));
    expect(layout.fieldNames, isNot(contains('state')));

    expect(layout.sections.map((s) => s.title), [null, 'Address', null, 'Contacts', 'Internal Notes']);
    expect(layout.sections[0].fields.map((f) => f.name), ['name', 'name', 'email']);
    expect(layout.sections[1].fields.map((f) => f.name), ['street', 'country_id']);

    final company = {'is_company': true, 'type': 'contact'};
    final person = {'is_company': false, 'type': 'delivery'};
    final vat = layout.sections[2].fields.first;
    expect(vat.label, 'NPWP');
    expect(vat.isVisible(company), isTrue);
    expect(vat.isVisible(person), isFalse);
    // Kondisi pada tab berlaku untuk field di dalamnya.
    final comment = layout.sections[4].fields.single;
    expect(comment.isVisible(company), isTrue);
    expect(comment.isVisible(person), isFalse);
  });

  test('values are formatted by field type', () {
    expect(formatValue(false, {'type': 'char'}), '');
    expect(formatValue(false, {'type': 'boolean'}), 'No');
    expect(formatValue(0, {'type': 'integer'}), '0');
    expect(formatValue(1234567.5, {'type': 'monetary'}, locale: 'en_US'), '1,234,567.50');
    expect(formatValue('sale', {
      'type': 'selection',
      'selection': [
        ['draft', 'Quotation'],
        ['sale', 'Sales Order'],
      ],
    }), 'Sales Order');
    expect(formatValue({'id': 3, 'display_name': 'PT Maju'}, {'type': 'many2one'}), 'PT Maju');
    expect(formatValue([12, 'PT Maju'], {'type': 'many2one'}), 'PT Maju');
    expect(
      formatValue([
        {'id': 1, 'display_name': 'VIP'},
        {'id': 2, 'display_name': 'Retail'},
      ], {'type': 'many2many'}),
      'VIP, Retail',
    );
    expect(formatValue([4, 5], {'type': 'one2many'}), '2 record(s)');
    expect(formatValue(<dynamic>[], {'type': 'many2many'}), '');
    expect(formatValue('<p>Halo <b>dunia</b></p><p>Baris 2</p>', {'type': 'html'}), 'Halo dunia\nBaris 2');
    expect(formatValue('2026-12-10', {'type': 'date'}, locale: 'en_US'), 'Dec 10, 2026');
    expect(formatValue('2026-12-10 03:30:00', {'type': 'datetime'}, locale: 'en_US'), contains('2026'));

    expect(
      buildSpecification(
        ['name', 'partner_id', 'tag_ids', 'image_1920', 'unknown'],
        {
          'name': {'type': 'char'},
          'partner_id': {'type': 'many2one'},
          'tag_ids': {'type': 'many2many'},
          'image_1920': {'type': 'binary'},
        },
      ),
      {
        'name': <String, dynamic>{},
        'partner_id': {
          'fields': {'display_name': <String, dynamic>{}},
        },
        'tag_ids': {
          'fields': {'display_name': <String, dynamic>{}},
          'limit': 40,
        },
      },
    );
  });
}
