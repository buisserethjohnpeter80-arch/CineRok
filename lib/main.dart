import 'package:flutter/material.dart';

void main() {
  runApp(const CineRokApp());
}

class CineRokApp extends StatelessWidget {
  const CineRokApp({super.key});

  @override
  Widget build(BuildContext context) {
    const background = Color(0xFF090B10);
    return MaterialApp(
      title: 'CineRok',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: background,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB7F36B),
          brightness: Brightness.dark,
          surface: const Color(0xFF13161D),
        ),
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const EditorHomePage(),
    );
  }
}

class EditorHomePage extends StatelessWidget {
  const EditorHomePage({super.key});

  static const lime = Color(0xFFB7F36B);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
              sliver: SliverList.list(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: lime,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.movie_creation_outlined,
                          color: Color(0xFF11150C),
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Text(
                        'CineRok',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                        ),
                      ),
                      const Spacer(),
                      IconButton.filledTonal(
                        onPressed: () {},
                        icon: const Icon(Icons.account_circle_outlined),
                        tooltip: 'Pwofil',
                      ),
                    ],
                  ),
                  const SizedBox(height: 34),
                  const Text(
                    'Bonjou, kreyatè 👋',
                    style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 14),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Ann fè yon bèl videyo.',
                    style: TextStyle(
                      fontSize: 28,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 23),
                  _CreateProjectCard(onTap: () {}),
                  const SizedBox(height: 30),
                  Row(
                    children: [
                      const Text(
                        'Pwojè resan yo',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () {},
                        child: const Text(
                          'Gade tout',
                          style: TextStyle(color: lime),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const _EmptyProjectsCard(),
                  const SizedBox(height: 30),
                  const Text(
                    'Zouti kreyatif',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 15),
                  const Row(
                    children: [
                      Expanded(
                        child: _ToolCard(
                          icon: Icons.auto_awesome,
                          title: 'Efè',
                          subtitle: 'Bay videyo a lavi',
                        ),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: _ToolCard(
                          icon: Icons.graphic_eq,
                          title: 'Son',
                          subtitle: 'Mizik ak vwa',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 26),
                  Center(
                    child: Text(
                      'KREYE SAN LIMIT',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.28),
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateProjectCard extends StatelessWidget {
  const _CreateProjectCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: EditorHomePage.lime,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'NOUVO PWOJÈ',
                      style: TextStyle(
                        color: Color(0xFF405327),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Kòmanse edite',
                      style: TextStyle(
                        color: Color(0xFF11150C),
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Enpòte yon videyo pou kòmanse',
                      style: TextStyle(
                        color: const Color(0xFF11150C).withValues(alpha: .7),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: const Color(0xFF11150C).withValues(alpha: .09),
                  borderRadius: BorderRadius.circular(17),
                ),
                child: const Icon(
                  Icons.add_rounded,
                  color: Color(0xFF11150C),
                  size: 30,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyProjectsCard extends StatelessWidget {
  const _EmptyProjectsCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 21),
      decoration: BoxDecoration(
        color: const Color(0xFF13161D),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: .055)),
      ),
      child: const Row(
        children: [
          Icon(
            Icons.video_library_outlined,
            color: Color(0xFF687080),
            size: 25,
          ),
          SizedBox(width: 13),
          Expanded(
            child: Text(
              'Pwojè ou yo ap parèt isit la.',
              style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 13),
            ),
          ),
          Icon(Icons.chevron_right, color: Color(0xFF687080)),
        ],
      ),
    );
  }
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF13161D),
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: Colors.white.withValues(alpha: .055)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: EditorHomePage.lime, size: 21),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 11),
          ),
        ],
      ),
    );
  }
}
