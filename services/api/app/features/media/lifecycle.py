async def queue_media_removal(tx, owner, media_id):
    await tx.execute(
        """UPDATE app.media_assets SET state = 'delete_pending',
                        expires_at = clock_timestamp(), version = version + 1
                        WHERE owner_id = %s AND id = %s AND kind IN ('ocr_image', 'avatar','roleplay_input','roleplay_audio')
                          AND state NOT IN ('delete_pending','deleted')""",
        (owner, media_id),
    )
