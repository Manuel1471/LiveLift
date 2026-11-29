"""Pace downstream TCP bytes between a local browser and the local demo."""

import argparse
import asyncio


async def relay(reader, writer, bytes_per_second=None):
    while chunk := await reader.read(8_192):
        if bytes_per_second:
            await asyncio.sleep(len(chunk) / bytes_per_second)
        writer.write(chunk)
        await writer.drain()
    writer.write_eof()


async def serve(listen_port, target_port, download_bps):
    async def connect(client_reader, client_writer):
        server_writer = None
        tasks = []
        try:
            server_reader, server_writer = await asyncio.open_connection("127.0.0.1", target_port)
            tasks = [
                asyncio.create_task(relay(client_reader, server_writer)),
                asyncio.create_task(relay(server_reader, client_writer, download_bps)),
            ]
            await asyncio.gather(*tasks)
        except ConnectionError:
            # Browsers can close the connection while a response is waiting to be paced.
            pass
        finally:
            for task in tasks:
                task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
            writers = [client_writer] if server_writer is None else [client_writer, server_writer]
            for writer in writers:
                writer.close()
            await asyncio.gather(*(writer.wait_closed() for writer in writers), return_exceptions=True)

    server = await asyncio.start_server(connect, "127.0.0.1", listen_port)
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--listen-port", type=int, required=True)
    parser.add_argument("--target-port", type=int, required=True)
    parser.add_argument("--download-bps", type=int, required=True, help="Downstream bytes per second")
    args = parser.parse_args()
    if args.download_bps <= 0:
        parser.error("--download-bps must be positive")
    if any(not 1 <= port <= 65_535 for port in (args.listen_port, args.target_port)):
        parser.error("Ports must be between 1 and 65535")
    if args.listen_port == args.target_port:
        parser.error("The listen and target ports must differ")
    asyncio.run(serve(args.listen_port, args.target_port, args.download_bps))
