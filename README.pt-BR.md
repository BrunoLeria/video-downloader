# Video Downloader

**Idiomas:** [English](README.md) | [Português (Brasil)](README.pt-BR.md)

Aplicativo Flutter para localizar mídia para download a partir de links
suportados e compartilhá-la rapidamente no Android ou iOS. Os vídeos do YouTube
são processados localmente, enquanto outras solicitações de extração são
enviadas para um backend Python configurável.

## Funcionalidades

- Extração de vídeo e áudio do YouTube; no Android, até 1080p, juntando vídeo
  e áudio no aparelho ([guia](docs/youtube.pt-BR.md))
- Reels e publicações do Instagram no Android por um yt-dlp embutido
  ([youtubedl-android](https://github.com/JunkFood02/youtubedl-android)),
  que se atualiza para a versão estável mais recente no máximo uma vez por dia
- Login opcional no Instagram para baixar reels que exigem conta
  ([guia](docs/instagram-login.pt-BR.md))
- Fotos e carrosséis do Instagram, com "Baixar todas" e compartilhamento de
  todos os itens de uma vez ([guia](docs/instagram-photos.pt-BR.md))
- Detecção de plataforma e normalização de URLs
- Seleção da qualidade do download
- Download rápido de MP4 e compartilhamento
- Exclusão opcional do arquivo temporário após o compartilhamento rápido
- Histórico de downloads e notificações
- Suporte para Android e iOS

## Requisitos

- Flutter SDK 3.13 ou mais recente
- Dart SDK 3.13 ou mais recente
- Python 3.10 ou mais recente
- Android Studio e Android SDK para builds Android
- Xcode para builds iOS

## Instalar dependências

```powershell
flutter pub get
python -m pip install yt-dlp
```

## Executar o backend de extração

Execute o backend a partir da raiz do projeto:

```powershell
python backend\example_backend.py
```

O servidor usa a porta `8000` e aceita requisições `POST` com este formato:

```json
{
  "url": "https://www.instagram.com/reel/ABC123/",
  "mode": "info",
  "platform": "instagram"
}
```

Use `"mode": "options"` para retornar as opções de mídia disponíveis.

Para testes locais no Android, configure o aplicativo para usar o redirecionamento
ADB:

```powershell
adb reverse tcp:8000 tcp:8000
```

Depois, configure no aplicativo a URL do backend:

```text
http://127.0.0.1:8000
```

Isso permite que o celular alcance o backend executado no PC por USB. O
redirecionamento não é necessário quando o backend estiver hospedado publicamente.

## Executar o aplicativo

Conecte um dispositivo ou inicialize um emulador:

```powershell
flutter devices
flutter run -d RQCY701ZPZZ
```

Para compilar e instalar um APK Android de release:

```powershell
flutter build apk --release
flutter install -d RQCY701ZPZZ
```

O APK é gerado em:

```text
build/app/outputs/flutter-apk/app-release.apk
```

## Testes

Execute a análise estática e todos os testes:

```powershell
flutter analyze
flutter test
```

## Relatórios de diagnóstico

Falhas de extração são armazenadas localmente e podem ser abertas em
**Configurações > Relatórios de diagnóstico**.

Cada relatório pode ser compartilhado como JSON ou aberto como uma issue
preenchida no GitHub. Os relatórios exportados incluem os URLs original e
normalizado, plataforma, URL do backend, erro, stack trace, versão do aplicativo
e modelo do dispositivo.

Reexecute um relatório exportado a partir da raiz do projeto:

```powershell
python backend\debug_report_replay.py debug-report.json
```

## Compartilhamento rápido temporário

A ação **Compartilhamento rápido (MP4)** baixa a melhor opção MP4 disponível e
abre a tela de compartilhamento da plataforma. Ative **Excluir após compartilhar
no download rápido** nas Configurações para excluir o arquivo temporário após o
compartilhamento.

Arquivos que não forem configurados para exclusão temporária permanecem na pasta
Downloads e são registrados no Histórico.

## Atalho no menu Compartilhar do Android

Links do Instagram e YouTube Shorts podem ser enviados diretamente pelo menu
Compartilhar do Android. O aplicativo reconhece o URL, extrai a mídia e abre
automaticamente a tela de compartilhamento rápido.

## Login do Instagram

O Instagram não libera muitos reels sem login. No Android, entre com sua conta
em **Configurações > Conta do Instagram** ou pelo botão **Entrar no Instagram**
que aparece quando um link exige login. A senha é digitada na própria página do
Instagram e o app guarda apenas a sessão, somente no aparelho.

Veja o guia completo: [Login do Instagram](docs/instagram-login.pt-BR.md).

## Fotos e carrosséis do Instagram

No Android, posts só com fotos e carrosséis (posts com várias fotos ou vídeos)
também são baixados, com as fotos na resolução original. Na pré-visualização,
cada item vira uma opção separada, e **Baixar todas** baixa o post inteiro. O
compartilhamento rápido envia todos os itens de uma vez.

Veja o guia completo: [Fotos e carrosséis do Instagram](docs/instagram-photos.pt-BR.md).

## Vídeos do YouTube em alta qualidade

No Android, o YouTube é baixado pelo yt-dlp embutido, que junta o melhor vídeo
H.264 (até 1080p) com o áudio original em um único MP4, usando o ffmpeg do
youtubedl-android. Isso permite baixar vídeos que não têm nenhum formato com
vídeo e áudio juntos, como muitos Shorts. Há também a opção de baixar só o
áudio (M4A). O ffmpeg aumenta o APK arm64 em cerca de 34 MB.

Veja o guia completo: [Vídeos do YouTube em alta qualidade](docs/youtube.pt-BR.md).

## Segurança do backend e uso responsável

- Implante o backend apenas em infraestrutura sob seu controle.
- Adicione autenticação, limite de requisições, lista de URLs permitidas e HTTPS antes de uma implantação pública.
- Restrinja as requisições às plataformas e tipos de conteúdo suportados pelo aplicativo.
- Mantenha o `yt-dlp` fixado em uma versão e revise atualizações antes do uso.
- Baixe e compartilhe apenas mídia que você tenha autorização para utilizar ou distribuir.
