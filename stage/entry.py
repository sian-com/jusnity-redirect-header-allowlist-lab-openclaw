"""舞台装置：ホストへの公開口。

hub を外部へ出られないネットワークだけに置くため、ホストから届いた通信をここで受けて、そのまま hub へ渡す。
接続先は hub:8000 に固定で、通信の中身は読まない。
"""
import asyncio


async def copy(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    try:
        while data := await reader.read(65536):
            writer.write(data)
            await writer.drain()
    except OSError:
        pass
    finally:
        writer.close()


async def relay(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    try:
        up_reader, up_writer = await asyncio.open_connection("hub", 8000)
    except OSError:
        writer.close()
        return
    await asyncio.gather(copy(reader, up_writer), copy(up_reader, writer))


async def main() -> None:
    async with await asyncio.start_server(relay, "0.0.0.0", 8000) as server:
        await server.serve_forever()


asyncio.run(main())
