# Nibmark の紹介ページ

Astro 7 + Tailwind CSS 4 のページを、Cloudflare の `cf` CLI で Workers に公開します。
アプリの zip は R2 に置き、`/download`(`src/pages/download.ts`)が返します。

## 手元で確認する

```sh
cd site
npm ci
npm run dev
```

## 最初の設定(Cloudflare のダッシュボード)

1. R2 を有効にして、`nibmark-downloads` という名前のバケットを作ります。公開アクセスはオフのままにします。
2. 「Workers & Pages」→「Create application」→「Import a repository」で、このリポジトリを選びます。
3. 次のように設定して「Save and Deploy」を押します。
   - Worker 名: `nibmark`
   - Root directory: `site`
   - Build command: `npx cf build`
   - Deploy command: `npx cf deploy --prebuilt`
   - Build watch paths: `site/*`

## アプリを公開・更新する

Apple シリコンの Mac で、リポジトリの一番上から実行します。

```sh
./scripts/build-app.sh
ditto -c -k --keepParent dist/Nibmark.app dist/Nibmark.zip
cd site
npm ci
npx cf auth login
npx cf r2 objects put Nibmark.zip --bucket-name nibmark-downloads \
  --file ../dist/Nibmark.zip --content-type application/zip
```

同じ名前で上書きするので、ページの再公開は要りません。
