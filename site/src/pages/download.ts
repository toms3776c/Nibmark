// このパスだけは事前生成せず、リクエストのたびに Worker で R2 の zip を返す。
import type { APIRoute } from 'astro';
import { env } from 'cloudflare:workers';

export const prerender = false;

const KEY = 'Nibmark.zip';

export const GET: APIRoute = async ({ request }) => {
  const object = await env.DOWNLOADS.get(KEY);
  if (!object) {
    return new Response('ダウンロードは準備中です。', {
      status: 404,
      headers: { 'Content-Type': 'text/plain; charset=utf-8' },
    });
  }

  // Worker が作る応答には public/_headers が効かないので、ここで付ける。
  return new Response(request.method === 'HEAD' ? null : object.body, {
    headers: {
      'Content-Type': 'application/zip',
      'Content-Disposition': `attachment; filename="${KEY}"`,
      'Content-Length': String(object.size),
      'Cache-Control': 'no-cache',
      'X-Content-Type-Options': 'nosniff',
      ETag: object.httpEtag,
    },
  });
};
