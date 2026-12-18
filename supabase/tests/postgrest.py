"""Exercise the Flutter feed's relationships and RPCs through local PostgREST."""

import base64
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import sys
import time
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

SCHOOL = '7612b62c-9db4-46a8-8fb2-77be080e25d1'
POST = '30000000-0000-0000-0000-000000000001'
BASE = sys.argv[1]


def token(actor):
    def encode(payload):
        return base64.urlsafe_b64encode(payload).rstrip(b'=').decode()

    header = encode(b'{"alg":"HS256","typ":"JWT"}')
    payload = encode(json.dumps({
        'role': 'authenticated',
        'sub': f'20000000-0000-0000-0000-00000000000{actor}',
    }).encode())
    claims = f'{header}.{payload}'
    signature = hmac.new(os.environ['ALUMNI_TEST_JWT_KEY'].encode(), claims.encode(), hashlib.sha256).digest()
    return f'{claims}.{encode(signature)}'


PROOF_SECRET = 'synthetic-quota-key-32-characters'


def worker_proof(name, args):
    stamp = int(time.time())
    message = '\n'.join(['fam-public-rpc-v1', name, args, str(stamp)]).encode()
    return f'{stamp}.' + hmac.new(PROOF_SECRET.encode(), message, hashlib.sha256).hexdigest()


def request(path, actor=None, params=None, body=None, proof=None):
    headers = {'Content-Type': 'application/json', 'Prefer': 'return=representation'}
    if proof:
        headers['x-fam-worker-proof'] = proof
    if actor:
        headers['Authorization'] = f'Bearer {token(actor)}'
    url = BASE + path + ('?' + urlencode(params) if params else '')
    req = Request(url, headers=headers, data=json.dumps(body).encode() if body is not None else None)
    try:
        with urlopen(req, timeout=10) as response:
            return response.status, json.load(response)
    except HTTPError as error:
        return error.code, json.load(error)


def main():
    dart = Path('lib/online.dart').read_text()
    literals = re.search(r'static const postFields\s*=\s*(.*?);', dart, re.DOTALL)[1]
    fields = ''.join(re.findall(r"'([^']*)'", literals))

    guest = request('posts', params={'select': 'id'})
    assert guest[0] in (401, 403, 404), guest
    assert request('posts', actor=4, params={'select': 'id'}) == (200, [])
    for name, payload in [('fam_public_post', {'post_id': POST}), ('fam_public_sitemap', {}),
                          ('fam_public_status', {'requested_status': '1000000000'}),
                          ('fam_public_status_sitemap', {}),
                          ('fam_public_story', {'post_id': POST, 'requested_status': None}),
                          ('fam_card_jpeg', {'target': POST}),
                          ('fam_photo_preview_id', {'requested_status': 1000000000})]:
        for actor in (None, 2, 4):
            status, detail = request('rpc/' + name, actor=actor, body=payload)
            assert status in (401, 403) and detail.get('code') == '42501', (name, actor, status, detail)
    status, public = request('posts', actor=1, body={
        'school_id': SCHOOL, 'body': 'Undangan terbuka', 'is_public': True,
    })
    assert status == 201, (status, public)
    public_id = public[0]['id']
    status, listed = request('rpc/fam_public_status_sitemap', body={},
                             proof=worker_proof('fam_public_status_sitemap', ''))
    assert status == 200, (status, listed)
    selector = {'post_id': public_id, 'requested_status': None}
    assert request('post_likes', actor=2, body={'post_id': public_id})[0] == 201
    status, story = request('rpc/fam_public_story', body=selector,
                            proof=worker_proof('fam_public_story', public_id + '|'))
    assert status == 200 and len(story) == 1, (status, story)
    assert set(story[0]) == {'id', 'body', 'created_at', 'photo_attached', 'status_id',
                             'mention_handle', 'likes', 'replies', 'reposts', 'views'}
    assert story[0]['likes'] == 1
    for actor in (None, 4):
        for table, payload in [
            ('posts', {'school_id': SCHOOL, 'body': 'Not authorized'}),
            ('post_likes', {'post_id': public_id}),
            ('post_comments', {'post_id': public_id, 'body': 'Not authorized'}),
            ('post_bookmarks', {'post_id': public_id}),
        ]:
            assert request(table, actor=actor, body=payload)[0] in (401, 403, 404), (actor, table)
    assert request('rpc/fam_public_story', body={'post_id': POST, 'requested_status': None},
                   proof=worker_proof('fam_public_story', POST + '|')) == (200, [])
    for private_table in ['post_comments', 'memberships', 'post_bookmarks', 'reply_notifications']:
        assert request(private_table, params={'limit': '1'})[0] in (401, 403, 404)

    status, created = request('posts', actor=2, body={
        'school_id': SCHOOL, 'body': 'Kutipan API', 'original_post_id': POST,
    })
    assert status == 201, (status, created)
    quote = created[0]['id']
    assert request('post_bookmarks', actor=2, body={'post_id': quote})[0] == 201
    status, saved = request('post_bookmarks', actor=2, params={
        'select': f'post_id,posts!inner({fields})', 'posts.school_id': f'eq.{SCHOOL}',
    })
    assert status == 200 and saved[0]['posts']['original']['id'] == POST, (status, saved)
    assert request('rpc/fam_post_metrics', actor=2, body={'ids': [quote]})[1][0]['bookmarked']
    assert request('rpc/fam_dashboard', actor=2, body={'sid': SCHOOL})[0] == 403
    assert request('rpc/fam_dashboard', actor=3, body={'sid': SCHOOL})[1]['approved'] == 3
    assert request('rpc/fam_record_post_views', actor=2, body={'ids': [POST]})[1][0]['view_count'] == 1
    print('PASS: PostgREST quote embedding, nested saved posts, metrics, views, and anonymous/pending/admin isolation')


if __name__ == '__main__':
    main()

