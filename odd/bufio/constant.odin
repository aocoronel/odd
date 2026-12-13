package odd_bufio

/*
Minimal size for a buffered Reader/Writer. If you need less than this, consider
using io.Reader/Writer and os.read and os.write directly.
*/
MIN_BUF_SIZE :: 1 << 4 // 16 bytes

/*
Maximum size for a buffered Reader/Writer. If you need more than this, consider
reviewing your architecture.
*/
MAX_BUF_SIZE :: max(i32) / 2 // 2 GBs

/*
Maxxed at 256. If there is a necessity for more than that, consider reviewing
your architecture.
*/
DEFAULT_MAX_CONSECUTIVE_ATTEMPTS: u8 : max(u8)
