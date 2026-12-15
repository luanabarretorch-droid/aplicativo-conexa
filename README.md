# CONEXA — conexões de verdade

Projeto inicial de uma experiência de relacionamento LGBTQIA+, destinada exclusivamente a maiores de 18 anos.

## O que existe nesta versão

- Página inicial responsiva em `index.html`.
- Prévia de perfil em `perfil.html`. Os dados do formulário são guardados apenas no navegador do aparelho, não são enviados para um servidor.
- Estrutura inicial do banco Supabase em `supabase/schema.sql`, com perfis, dados privados, curtidas, matches, mensagens, bloqueios, denúncias e assinaturas, protegidos por Row Level Security.
- Publicação automática pelo GitHub Actions em `.github/workflows/deploy.yml`.

## O que ainda não está ativo

O cadastro/login online, descoberta de perfis reais, curtidas e matches automáticos, chat, upload seguro de fotos, moderação, verificação de idade e pagamentos ainda precisam de implementação e testes. Não use esta versão como serviço de encontros em produção.

## Publicar no GitHub Pages

No repositório, abra **Settings → Pages** e selecione **GitHub Actions** em Build and deployment. O workflow publica o conteúdo da raiz do repositório sempre que houver push na branch `main).

## Configurar o Supabase

1. Crie o projeto no Supabase.
2. Abra **SQL Editor → New query**.
3. Copie o conteúdo de `supabase/schema.sql` e execute.
4. Configure autenticação e políticas de Storage antes de habilitar cadastro e fotos.
5. Nunca publique a chave `service_role` no site ou no GitHub.

## Segurança e privacidade

O CONEXA foi pensado para maiores de 18 anos. Antes de qualquer lançamento público, implemente verificação etária apropriada, denúncia e bloqueio funcionais, moderação, política de privacidade, termos de uso, exclusão de conta e revisão das regras de acesso.
