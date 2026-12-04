class Usuario {
  final String idUsuario;
  final String nome;
  final String email;
  final String? fotoUrl;
  final String moedaPadrao;
  final String? viagemAtivaId;
  final bool premium;

  Usuario({
    required this.idUsuario,
    required this.nome,
    required this.email,
    this.fotoUrl,
    this.moedaPadrao = 'BRL',
    this.viagemAtivaId,
    this.premium = false,
  });

  factory Usuario.fromJson(Map<String, dynamic> json) {
    return Usuario(
      idUsuario: json['id'] as String? ?? '',
      nome: json['nome'] ?? '',
      email: json['email'] ?? '',
      fotoUrl: json['foto_url'],
      moedaPadrao: json['moeda_padrao'] ?? 'BRL',
      viagemAtivaId: json['viagem_ativa_id'] as String?,
      // Coluna nova (migracao_v8.sql) — se ainda não existir no banco, o
      // Supabase não devolve a chave; coalesce para false evita null.
      premium: json['premium'] as bool? ?? false,
    );
  }
}
