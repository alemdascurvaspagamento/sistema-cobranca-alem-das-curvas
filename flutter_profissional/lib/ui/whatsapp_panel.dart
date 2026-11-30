import 'package:flutter/material.dart';

import '../billing/billing_store.dart';
import '../data/whatsapp_auto.dart';
import 'cf_theme.dart';
import 'widgets.dart';

/// Painel "Mensagens automáticas no WhatsApp" (Configurações).
/// Só aparece para contas de teste enquanto a novidade está em teste.
class WhatsAppAutoPanel extends StatefulWidget {
  const WhatsAppAutoPanel({super.key});
  @override
  State<WhatsAppAutoPanel> createState() => _WhatsAppAutoPanelState();
}

class _WhatsAppAutoPanelState extends State<WhatsAppAutoPanel> {
  final wa = WhatsAppAuto.instance;
  late final phone = TextEditingController(text: wa.myPhone);
  bool busy = false;
  String? notice;

  @override
  void dispose() {
    phone.dispose();
    super.dispose();
  }

  Future<void> _set(void Function(WhatsAppAuto w) change) async {
    setState(() {
      busy = true;
      notice = null;
    });
    final ok = await wa.update(change);
    if (!mounted) return;
    setState(() {
      busy = false;
      if (!ok) notice = 'Não foi possível salvar. Confira a internet e tente de novo.';
    });
  }

  Future<void> _test() async {
    setState(() {
      busy = true;
      notice = null;
    });
    wa.myPhone = phone.text.trim();
    final err = await wa.sendTest();
    if (!mounted) return;
    setState(() {
      busy = false;
      notice = err ?? 'Enviamos uma confirmação de exemplo para o seu WhatsApp.';
    });
  }

  Future<void> _preview() async {
    setState(() => busy = true);
    final (items, err) = await wa.preview();
    if (!mounted) return;
    setState(() => busy = false);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('O que vai sair'),
        content: SizedBox(
          width: 420,
          child: err != null
              ? Text(err)
              : items.isEmpty
                  ? const Text('Nada programado para hoje e amanhã com as escolhas atuais.')
                  : ListView(shrinkWrap: true, children: [
                      for (final i in items)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(i.ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                              color: i.ok ? CF.green : CF.amber),
                          title: Text(i.client, style: CF.body(15, weight: FontWeight.w600)),
                          subtitle: Text(i.ok ? i.label : '${i.label}: sem WhatsApp cadastrado',
                              style: CF.body(13, color: CF.muted)),
                        ),
                    ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
      ),
    );
  }

  Future<void> _pickExcluded() async {
    final store = BillingStore.instance;
    final chosen = {...wa.excluded};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Quem não recebe mensagens'),
          content: SizedBox(
            width: 420,
            child: ListView(shrinkWrap: true, children: [
              for (final p in store.activePlans)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: chosen.contains(p.id),
                  onChanged: (v) => set(() => v == true ? chosen.add(p.id) : chosen.remove(p.id)),
                  title: Text(p.name),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    if (ok == true) await _set((w) => w.excluded = chosen);
  }

  Widget _hour(int value, int from, int to, void Function(int) onPick) => DropdownButton<int>(
        value: value.clamp(from, to),
        onChanged: busy ? null : (h) => h == null ? null : onPick(h),
        items: [
          for (var h = from; h <= to; h++) DropdownMenuItem(value: h, child: Text('${h.toString().padLeft(2, '0')}:00')),
        ],
      );

  Widget _days(int value, List<int> options, void Function(int) onPick, String suffix) => DropdownButton<int>(
        value: options.contains(value) ? value : options.first,
        onChanged: busy ? null : (d) => d == null ? null : onPick(d),
        items: [for (final d in options) DropdownMenuItem(value: d, child: Text('$d ${d == 1 ? 'dia' : 'dias'} $suffix'))],
      );

  Widget _switch(String title, String sub, bool v, void Function(bool) on) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: v,
        onChanged: busy ? null : on,
        title: Text(title, style: CF.body(15, weight: FontWeight.w700)),
        subtitle: Text(sub, style: CF.body(13, color: CF.muted)),
      );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: wa,
        builder: (context, _) {
          if (!wa.allowed || !wa.loaded) return const SizedBox.shrink();
          final n = wa.excluded.length;
          return Panel(
            icon: Icons.chat_rounded,
            color: CF.whatsapp,
            title: 'Mensagens automáticas no WhatsApp',
            child: Material(
              type: MaterialType.transparency,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: CF.violetBg, borderRadius: BorderRadius.circular(10)),
                child: Text('Em teste: por enquanto, só números autorizados recebem as mensagens.',
                    style: CF.body(13, color: CF.violet, weight: FontWeight.w600)),
              ),
              const SizedBox(height: 6),
              _switch(
                'Ligar mensagens automáticas',
                'Saem do WhatsApp oficial do Léguno, em seu nome. Com a chave desligada, nada é enviado.',
                wa.enabled,
                (v) => _set((w) => w.enabled = v),
              ),
              if (wa.enabled) ...[
                const Divider(),
                _switch('Confirmar a aula na véspera', 'O cliente responde "Confirmo" ou "Preciso remarcar".',
                    wa.confirmOn, (v) => _set((w) => w.confirmOn = v)),
                if (wa.confirmOn)
                  Row(children: [
                    Expanded(child: Text('Horário do envio', style: CF.body(14))),
                    _hour(wa.confirmHour, 12, 21, (h) => _set((w) => w.confirmHour = h)),
                  ]),
                const Divider(),
                _switch('Lembrar antes do vencimento', 'Leva o resumo do mês e o botão "Pagar com Pix", como a cobrança do app.',
                    wa.chargeBeforeOn, (v) => _set((w) => w.chargeBeforeOn = v)),
                if (wa.chargeBeforeOn)
                  Row(children: [
                    Expanded(child: Text('Quando', style: CF.body(14))),
                    _days(wa.chargeBeforeDays, const [1, 2, 3, 5], (d) => _set((w) => w.chargeBeforeDays = d), 'antes'),
                  ]),
                _switch('Lembrar no dia do vencimento', '', wa.chargeDueOn, (v) => _set((w) => w.chargeDueOn = v)),
                _switch('Avisar quando ficar em aberto', 'Uma única mensagem depois do vencimento.',
                    wa.chargeLateOn, (v) => _set((w) => w.chargeLateOn = v)),
                if (wa.chargeLateOn)
                  Row(children: [
                    Expanded(child: Text('Quando', style: CF.body(14))),
                    _days(wa.chargeLateDays, const [1, 3, 5, 7], (d) => _set((w) => w.chargeLateDays = d), 'depois'),
                  ]),
                if ((wa.chargeBeforeOn || wa.chargeDueOn || wa.chargeLateOn) && BillingStore.instance.pixKey.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      'Cadastre sua chave Pix para os lembretes de pagamento saírem: '
                      'eles levam o botão "Pagar com Pix", igual à cobrança do app.',
                      style: CF.body(13, color: CF.amber, weight: FontWeight.w600),
                    ),
                  ),
                if (wa.chargeBeforeOn || wa.chargeDueOn || wa.chargeLateOn)
                  Row(children: [
                    Expanded(child: Text('Horário dos lembretes de pagamento', style: CF.body(14))),
                    _hour(wa.chargeHour, 8, 18, (h) => _set((w) => w.chargeHour = h)),
                  ]),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_off_rounded),
                  title: Text('Clientes que não recebem', style: CF.body(15, weight: FontWeight.w700)),
                  subtitle: Text(n == 0 ? 'Todos recebem' : '$n ${n == 1 ? 'cliente' : 'clientes'} fora',
                      style: CF.body(13, color: CF.muted)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: busy ? null : _pickExcluded,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: busy ? null : _preview,
                    icon: const Icon(Icons.visibility_rounded, size: 18),
                    label: const Text('Ver o que vai sair hoje e amanhã'),
                  ),
                ),
              ],
              const Divider(),
              Text('Testar no seu WhatsApp', style: CF.body(15, weight: FontWeight.w700)),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Seu WhatsApp com DDD', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: busy ? null : _test,
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: const Text('Mandar teste'),
                ),
              ]),
              if (notice != null) ...[
                const SizedBox(height: 8),
                Text(notice!, style: CF.body(14, color: CF.muted)),
              ],
              if (wa.replies.isNotEmpty) ...[
                const Divider(),
                Text('Respostas dos clientes', style: CF.body(15, weight: FontWeight.w700)),
                for (final r in wa.replies.take(8))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(r.confirmed ? Icons.check_circle_rounded : Icons.event_repeat_rounded,
                        color: r.confirmed ? CF.green : CF.amber),
                    title: Text(r.clientName, style: CF.body(14, weight: FontWeight.w600)),
                    subtitle: Text(
                      '${r.confirmed ? 'Confirmou' : 'Pediu para remarcar'}'
                      '${r.date == null ? '' : ' a aula de ${r.date!.day.toString().padLeft(2, '0')}/${r.date!.month.toString().padLeft(2, '0')}'}',
                      style: CF.body(13, color: CF.muted),
                    ),
                  ),
              ],
            ]),
            ),
          );
        },
      );
}
