import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config.dart';
import '../ui/legal.dart';
import '../ui/support_request.dart';

import '../billing/apple_paywall.dart';
import '../billing/apple_products.dart';
import '../billing/billing_screen.dart' show openPixSettings, openSecondPixSettings;
import '../billing/billing_store.dart';
import '../billing/checkout.dart';
import '../data/export.dart';
import '../data/morning_brief.dart';
import '../secretary/assistant.dart';
import '../ui/cf_theme.dart';
import '../booking.dart';
import '../fiscal/fiscal_demo.dart';
import '../calendar_feed.dart';
import '../ui/confirmations.dart';
import '../ui/start_guide.dart';
import '../ui/widgets.dart';

/// Configurações: chave Pix, conta e sincronização de agenda.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this.email,
    this.onSignOut,
    this.onLeaveDemo,
  });
  final String? email;
  final VoidCallback? onSignOut;
  final VoidCallback? onLeaveDemo;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final store = BillingStore.instance;

  @override
  void initState() {
    super.initState();
    // Léguno Fiscal (demonstração): nos apps, só aparece para contas de teste.
    loadFiscalBeta();
  }

  /// Excluir a conta (exigência da Apple e da LGPD). Pede para digitar EXCLUIR.
  Future<void> _deleteAccount() async {
    final typed = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Excluir minha conta?'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text(
              'Isso apaga para sempre seus clientes, agenda, cobranças, despesas e configurações do Léguno. '
              'Não dá para desfazer. Se quiser guardar uma cópia, use antes "Baixar meus dados".',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: typed,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) => setLocal(() {}),
              decoration: const InputDecoration(labelText: 'Para confirmar, digite EXCLUIR'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: CF.red),
              onPressed: typed.text.trim().toUpperCase() == 'EXCLUIR' ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Excluir para sempre'),
            ),
          ],
        ),
      ),
    );
    typed.dispose();
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await Supabase.instance.client.rpc('cf_delete_my_account');
      messenger.showSnackBar(SnackBar(
        content: Text(result == 'account_deleted'
            ? 'Sua conta foi excluída.'
            : 'Seus dados do Léguno foram apagados. Seu login continua porque você usa outro sistema da Além das Curvas.'),
      ));
      widget.onSignOut?.call();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Não foi possível excluir agora. Verifique a internet e tente de novo, ou fale com o suporte.'),
      ));
    }
  }

  Future<void> _download() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await downloadMyData(store);
      messenger.showSnackBar(const SnackBar(content: Text('Planilha baixada. Procure na pasta Downloads.')));
    } catch (e) {
      messenger.showSnackBar(const SnackBar(content: Text('Não foi possível baixar a planilha. Tente de novo.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cloud = store.isCloud;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PageTitle('Configurações', icon: Icons.tune_rounded, color: CF.ink),
      const SizedBox(height: 14),
      AnimatedBuilder(
        animation: store,
        builder: (context, _) => KpiRow([
          KpiCard(
            icon: Icons.workspace_premium_rounded,
            label: AppConfig.hidePricing ? 'Conta' : 'Plano',
            value: store.subscription == null
                ? 'Demonstração'
                : (AppConfig.agendaOnly ? 'Agenda' : AppConfig.hidePricing ? 'Ativa' : store.subscription!.planName),
            color: CF.amber,
            accent: true,
          ),
          if (!AppConfig.agendaOnly) KpiCard(
            icon: Icons.qr_code_2_rounded,
            label: 'Pix',
            value: store.pixKey.isEmpty ? 'Sem chave' : 'Ativo',
            hint: store.pixKey.isEmpty ? 'Cadastre abaixo' : 'Nas cobranças pelo WhatsApp',
            color: CF.pix,
            accent: true,
          ),
          KpiCard(
            icon: Icons.cloud_done_rounded,
            label: 'Dados',
            value: cloud ? 'Na nuvem' : 'Neste aparelho',
            hint: cloud ? 'Salvos na sua conta' : 'Só na demonstração',
            color: CF.green,
            accent: true,
          ),
        ]),
      ),
      // Pix serve à cobrança, que não existe no app do iPhone/iPad.
      if (!AppConfig.agendaOnly) const SizedBox(height: 14),
      if (!AppConfig.agendaOnly) AnimatedBuilder(
        animation: store,
        builder: (context, _) => Panel(
          icon: Icons.qr_code_2_rounded,
          color: CF.pix,
          title: 'Pix',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Vai na cobrança pelo WhatsApp e gera o Pix copia e cola e o QR Code já com o valor de cada cliente.',
                style: CF.body(14, color: CF.muted, height: 1.35)),
            const SizedBox(height: 10),
            if (store.pixKey.isEmpty)
              Text('Nenhuma chave cadastrada.', style: CF.body(15, weight: FontWeight.w600))
            else ...[
              Text('${store.hasSecondPix ? '${store.pixLabelOf(1)}: ' : 'Chave: '}${store.pixKey}',
                  style: CF.body(15, weight: FontWeight.w600)),
              if (store.pixName.isNotEmpty || store.pixCity.isNotEmpty)
                Text([store.pixName, store.pixCity].where((e) => e.isNotEmpty).join(' · '),
                    style: CF.body(14, color: CF.muted)),
              if (store.hasSecondPix) ...[
                const SizedBox(height: 6),
                Text('${store.pixLabelOf(2)}: ${store.pixKey2}', style: CF.body(15, weight: FontWeight.w600)),
                Text('Usada por ${store.plans.where((p) => p.active && p.pixChoice == 2).length} '
                    'de ${store.plans.where((p) => p.active).length} ${store.terms.clients}. Escolha na ficha de cada um.',
                    style: CF.body(14, color: CF.muted)),
              ],
            ],
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton(
                onPressed: () => openPixSettings(context),
                child: Text(store.pixKey.isEmpty ? 'Cadastrar Pix' : 'Alterar dados do Pix'),
              ),
              if (store.pixKey.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => openSecondPixSettings(context),
                  icon: Icon(store.hasSecondPix ? Icons.edit_rounded : Icons.add_rounded, size: 18),
                  label: Text(store.hasSecondPix ? 'Alterar segunda chave' : 'Adicionar segunda chave'),
                ),
            ]),
          ]),
        ),
      ),
      if (cloud) ...[
        const SizedBox(height: 14),
        AnimatedBuilder(animation: store, builder: (context, _) => _SubscriptionPanel(store: store)),
      ],
      const SizedBox(height: 14),
      Panel(
        icon: Icons.download_rounded,
        color: CF.blue,
        title: 'Seus dados',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            'Baixe tudo numa planilha do Excel: resumo por mês, cobranças, pagamentos, clientes, '
            'atendimentos alterados, despesas, ganhos extras e feriados. Os dados são seus: '
            'guarde como cópia ou leve para o contador.',
            style: CF.body(14, color: CF.muted, height: 1.35),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _download,
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('Baixar meus dados (planilha)'),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      Panel(
        padding: const EdgeInsets.symmetric(vertical: 4),
        color: CF.whatsapp,
        child: ListTile(
          leading: const Icon(Icons.event_available_rounded, color: CF.brand),
          title: Text('Agendamento online', style: CF.body(16, weight: FontWeight.w700)),
          subtitle: Text('Agora fica no topo da Agenda. Aqui você ajusta os horários.', style: CF.body(14, color: CF.muted)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => openBookingSettings(context),
        ),
      ),
      const SizedBox(height: 14),
      Panel(
        padding: const EdgeInsets.symmetric(vertical: 4),
        color: CF.whatsapp,
        child: ListTile(
          leading: const Icon(Icons.chat_rounded, color: CF.whatsapp),
          title: Text('Confirmação pelo WhatsApp', style: CF.body(16, weight: FontWeight.w700)),
          subtitle: Text('Mensagem que vai ao tocar em "Confirmar" na agenda do dia', style: CF.body(14, color: CF.muted)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => openConfirmTemplate(context),
        ),
      ),
      const SizedBox(height: 14),
      const _AssistantPanel(),
      // Agenda Grátis não recebe e-mails (resumo da manhã só para quem tem plano).
      if (cloud && !store.isFree) ...[
        const SizedBox(height: 14),
        const _MorningBriefPanel(),
      ],
      ValueListenableBuilder<bool>(
        valueListenable: fiscalBetaAllowed,
        builder: (_, __, ___) => fiscalDemoEnabled
            ? const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SizedBox(height: 14), FiscalDemoEntry()])
            : const SizedBox.shrink(),
      ),
      const SizedBox(height: 14),
      Panel(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ListTile(
          leading: const Icon(Icons.sync_rounded, color: CF.ink),
          title: Text('Ver no seu calendário', style: CF.body(16, weight: FontWeight.w700)),
          subtitle: Text('Office 365/Outlook, Google Agenda e iPhone', style: CF.body(14, color: CF.muted)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => openCalendarFeed(context),
        ),
      ),
      const SizedBox(height: 14),
      Panel(
        icon: Icons.support_agent_rounded,
        color: CF.brand,
        title: 'Ajuda e contato',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Dúvida, problema ou ideia? Escreva para a equipe do Léguno.',
              style: CF.body(14.5, color: CF.muted, height: 1.3)),
          const SizedBox(height: 10),
          if (widget.onSignOut != null) ...[
            FilledButton.icon(
              onPressed: () => showSupportRequest(context),
              icon: const Icon(Icons.edit_note_rounded, size: 20),
              label: const Text('Escrever para a equipe'),
            ),
            const SizedBox(height: 8),
          ],
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: () => launchUrl(
                Uri(scheme: 'mailto', path: AppConfig.supportEmail, queryParameters: {'subject': 'Léguno: ajuda'}),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.mail_rounded, size: 18),
              label: Text(AppConfig.supportEmail),
            ),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 4, children: [
            TextButton(onPressed: () => openLegal(context, LegalDoc.terms), child: const Text('Termos de Uso')),
            TextButton(onPressed: () => openLegal(context, LegalDoc.privacy), child: const Text('Política de Privacidade')),
          ]),
        ]),
      ),
      const SizedBox(height: 14),
      Panel(
        icon: Icons.manage_accounts_rounded,
        color: CF.ink,
        title: 'Conta',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(cloud ? Icons.cloud_done_rounded : Icons.science_rounded, color: cloud ? CF.green : CF.amber),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                cloud
                    ? 'Conectado como ${widget.email ?? ''}. Tudo o que você muda é salvo na nuvem.'
                    : 'Você está na demonstração. Os dados são de exemplo e somem ao fechar.',
                style: CF.body(15),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                await StartGuide.instance.showAgain();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(const SnackBar(content: Text('Pronto. O guia "Comece por aqui" voltou para o Início.')));
              },
              icon: const Icon(Icons.rocket_launch_rounded, size: 18),
              label: const Text('Mostrar o guia de início de novo'),
            ),
          ),
          const SizedBox(height: 4),
          if (widget.onSignOut != null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: widget.onSignOut,
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Sair da conta'),
              ),
            ),
          if (widget.onSignOut != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: CF.red),
                onPressed: _deleteAccount,
                icon: const Icon(Icons.delete_forever_rounded, size: 18),
                label: const Text('Excluir minha conta'),
              ),
            ),
          ],
          if (widget.onLeaveDemo != null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: widget.onLeaveDemo,
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Sair da demonstração'),
              ),
            ),
        ]),
      ),
    ]);
  }
}

/// Situação da assinatura e os planos.
class _SubscriptionPanel extends StatelessWidget {
  const _SubscriptionPanel({required this.store});
  final BillingStore store;

  @override
  Widget build(BuildContext context) {
    final sub = store.subscription;
    final now = DateTime.now();
    String date(DateTime? d) => d == null
        ? ''
        : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    var (String title, String detail, Color color) = switch (sub?.state) {
      'courtesy' => ('Conta cortesia', 'Acesso completo, sem cobrança.', CF.green),
      'active' => (
          'Plano ${sub!.planName}${sub.founder ? ' · fundador' : ''}',
          sub.status == 'canceled'
              ? 'Cancelado. Você usa até ${date(sub.currentPeriodEnd)}.'
              : 'Em dia. Próxima cobrança em ${date(sub.currentPeriodEnd)}.',
          CF.green,
        ),
      'grace' => ('Pagamento em atraso', 'Acesso garantido até ${date(sub!.currentPeriodEnd?.add(const Duration(days: 7)))}.', CF.red),
      'read_only' => (
          'Agenda Grátis',
          'Sua agenda e seus alunos ficam liberados para sempre, sem custo. Para cobrar no WhatsApp, '
              'controlar o financeiro e ver relatórios, escolha um plano abaixo.',
          CF.brand,
        ),
      _ => (
          'Teste grátis',
          sub == null
              ? '30 dias com tudo liberado.'
              : 'Faltam ${sub.trialDaysLeft(now)} dias (até ${date(sub.trialEndsAt)}). Tudo liberado, sem cartão.',
          CF.amber,
        ),
    };
    final t = store.terms;
    // Nas lojas não aparecem plano nem preço (regra da Apple e do Google), salvo no iPhone com a compra pela Apple.
    final storeApp = AppConfig.hidePricing && !AppConfig.appleIap;
    if (storeApp) {
      final free = AppConfig.agendaOnly || sub?.state == 'read_only';
      title = free ? 'Agenda liberada' : 'Acesso liberado';
      detail = free ? 'Sua agenda e seus alunos estão liberados.' : 'Sua conta está ativa.';
      color = free ? CF.brand : CF.green;
    }
    return Panel(
      icon: Icons.workspace_premium_rounded,
      color: CF.amber,
      title: storeApp ? 'Sua conta' : 'Assinatura',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: CF.body(18, weight: FontWeight.w700, color: color)),
        Text(detail, style: CF.body(14.5, color: CF.muted, height: 1.35)),
        if (AppConfig.appleIap && sub?.isCourtesy != true) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: () => showApplePaywall(context),
              icon: const Icon(Icons.workspace_premium_rounded),
              label: const Text('Ver planos'),
            ),
            if (sub?.source == 'apple')
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse(AppleProducts.manageUrl), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.settings_rounded),
                label: const Text('Gerenciar assinatura'),
              ),
          ]),
        ],
        if (sub?.isCourtesy != true && !AppConfig.hidePricing) ...[
          const SizedBox(height: 12),
          PlanChooser(store: store, clients: t.clients, clientsTitle: t.clientsTitle),
          if (sub?.state == 'trialing' || sub == null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: CF.amberBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: CF.lap),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.star_rounded, color: CF.amber),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: 'Oferta de fundador: ', style: CF.body(14.5, weight: FontWeight.w800, color: CF.amber)),
                    TextSpan(
                      text: 'assine durante o teste e tenha o Profissional por R\$ 39,90/mês, preço mantido enquanto a assinatura estiver ativa. '
                          'Só para as primeiras 100 contas.',
                      style: CF.body(14.5, color: CF.text, height: 1.35),
                    ),
                  ])),
                ),
              ]),
            ),
          ],
        ],
      ]),
    );
  }
}



/// Resumo da manhã por e-mail: liga, escolhe a hora e manda um teste.
class _MorningBriefPanel extends StatefulWidget {
  const _MorningBriefPanel();
  @override
  State<_MorningBriefPanel> createState() => _MorningBriefPanelState();
}

class _MorningBriefPanelState extends State<_MorningBriefPanel> {
  final brief = MorningBrief.instance;
  bool busy = false;
  String? notice;

  Future<void> _set({bool? on, int? hour}) async {
    setState(() {
      busy = true;
      notice = null;
    });
    final ok = await brief.setChoice(on: on, hour: hour);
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
    final err = await brief.sendTest();
    if (!mounted) return;
    setState(() {
      busy = false;
      notice = err ?? 'Enviamos um resumo de teste para o e-mail da sua conta.';
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: brief,
        builder: (context, _) => Panel(
          icon: Icons.wb_sunny_rounded,
          color: CF.amber,
          title: 'Resumo da manhã',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: brief.emailOn,
              onChanged: busy || !brief.loaded ? null : (v) => _set(on: v),
              title: Text('Receber por e-mail', style: CF.body(16, weight: FontWeight.w700)),
              subtitle: Text(
                'Todo dia, seus atendimentos, cobranças a receber e contas a pagar, no e-mail da sua conta.',
                style: CF.body(14, color: CF.muted),
              ),
            ),
            if (brief.emailOn) ...[
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: Text('Horário do envio', style: CF.body(15, weight: FontWeight.w600))),
                DropdownButton<int>(
                  value: brief.sendHour,
                  onChanged: busy ? null : (h) => h == null ? null : _set(hour: h),
                  items: [
                    for (var h = 5; h <= 11; h++)
                      DropdownMenuItem(value: h, child: Text('${h.toString().padLeft(2, '0')}:00')),
                  ],
                ),
              ]),
            ],
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: busy || !brief.loaded ? null : _test,
                icon: const Icon(Icons.send_rounded, size: 18),
                label: const Text('Enviar um teste agora'),
              ),
            ),
            if (notice != null) Text(notice!, style: CF.body(14, color: CF.muted)),
          ]),
        ),
      );
}


/// Meu assistente virtual: Léa ou Léo e o jeito de cada um falar com você.
class _AssistantPanel extends StatelessWidget {
  const _AssistantPanel();

  @override
  Widget build(BuildContext context) {
    final prefs = AssistantPrefs.instance;
    final store = BillingStore.instance;
    final money = !store.isFree && !AppConfig.agendaOnly;
    return AnimatedBuilder(
      animation: prefs,
      builder: (context, _) {
        Widget sw(String title, String sub, bool v, void Function(bool) set) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: v,
              onChanged: set,
              title: Text(title, style: CF.body(16, weight: FontWeight.w700)),
              subtitle: Text(sub, style: CF.body(14, color: CF.muted)),
            );
        return Panel(
          icon: Icons.support_agent_rounded,
          color: CF.blue,
          title: 'Meu assistente virtual',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 12, runSpacing: 12, children: [
              for (final w in AssistantWho.values)
                ChoiceChip(
                  avatar: CircleAvatar(backgroundImage: AssetImage(assistantAsset(w, AssistantPose.recepcao))),
                  label: Text('${w.name} · ${w.role.split(' ').skip(1).join(' ')}'),
                  selected: prefs.who == w,
                  onSelected: (_) => prefs.choose(w),
                ),
            ]),
            const SizedBox(height: 6),
            sw('Mostrar o assistente', 'No canto do Início, com o balão do dia.', prefs.enabled, (v) => prefs.update(enabled: v)),
            sw('Animações', 'Movimentos curtos ao aparecer.', prefs.animations, (v) => prefs.update(animations: v)),
            sw('Mensagens motivacionais', 'Saudações e parabéns quando está tudo em dia.', prefs.motivational,
                (v) => prefs.update(motivational: v)),
            if (money)
              sw('Alertas financeiros', 'Cobranças em atraso, vencimentos e contas a pagar.', prefs.financeAlerts,
                  (v) => prefs.update(financeAlerts: v)),
            sw('Lembretes de agenda', 'Atendimentos que passaram sem marcar.', prefs.agendaReminders,
                (v) => prefs.update(agendaReminders: v)),
            Row(children: [
              Expanded(child: Text('Com que frequência ele fala', style: CF.body(15, weight: FontWeight.w600))),
              DropdownButton<String>(
                value: prefs.frequency,
                onChanged: (v) => v == null ? null : prefs.update(frequency: v),
                items: const [
                  DropdownMenuItem(value: 'sempre', child: Text('Sempre')),
                  DropdownMenuItem(value: 'normal', child: Text('Quando há novidade')),
                  DropdownMenuItem(value: 'pouco', child: Text('Só no urgente')),
                ],
              ),
            ]),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => prefs.setMinimized(!prefs.minimized),
                icon: Icon(prefs.minimized ? Icons.open_in_full_rounded : Icons.close_fullscreen_rounded, size: 18),
                label: Text(prefs.minimized ? 'Mostrar o balão de novo' : 'Minimizar o assistente'),
              ),
            ),
          ]),
        );
      },
    );
  }
}
