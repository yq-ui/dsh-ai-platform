package io.github.ccch1mneyyy.dsh_app.runtime

import org.tukaani.xz.SeekableInputStream
import java.io.RandomAccessFile

/** 手工归档安装时并行 XZ 解码器需要可随机访问的文件输入。 */
internal class FileSeekableInputStream(private val file: RandomAccessFile) : SeekableInputStream() {
    override fun length(): Long = file.length()
    override fun position(): Long = file.filePointer
    override fun seek(pos: Long) { file.seek(pos) }

    override fun read(): Int {
        val one = ByteArray(1)
        return if (read(one, 0, 1) < 0) -1 else one[0].toInt() and 0xff
    }

    override fun read(b: ByteArray, off: Int, len: Int): Int {
        if (len == 0) return 0
        val n = file.read(b, off, len)
        return if (n < 0) -1 else n
    }

    override fun close() = file.close()
}
