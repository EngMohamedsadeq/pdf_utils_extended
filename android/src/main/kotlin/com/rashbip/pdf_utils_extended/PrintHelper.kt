package com.rashbip.pdf_utils_extended

import android.app.Activity
import android.content.Context
import android.os.Bundle
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import java.io.FileInputStream
import java.io.FileOutputStream

fun printPdfFile(path: String, jobName: String, activity: Activity) {
    val sourceFile = requireExistingFile(path)
    val printManager = activity.getSystemService(Context.PRINT_SERVICE) as? PrintManager
        ?: throw IllegalStateException("PrintManager service is unavailable")

    val safeJobName = jobName.ifBlank { "PDF Print Job" }

    val pda = object : PrintDocumentAdapter() {
        override fun onLayout(
            oldAttributes: PrintAttributes?,
            newAttributes: PrintAttributes,
            cancellationSignal: CancellationSignal?,
            callback: LayoutResultCallback,
            extras: Bundle?
        ) {
            if (cancellationSignal?.isCanceled == true) {
                callback.onLayoutCancelled()
                return
            }

            val pdfInfo = PrintDocumentInfo.Builder(safeJobName)
                .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
                .build()

            callback.onLayoutFinished(pdfInfo, true)
        }

        override fun onWrite(
            pages: Array<out PageRange>?,
            destination: ParcelFileDescriptor,
            cancellationSignal: CancellationSignal?,
            callback: WriteResultCallback
        ) {
            var input: FileInputStream? = null
            var output: FileOutputStream? = null

            try {
                if (cancellationSignal?.isCanceled == true) {
                    callback.onWriteCancelled()
                    return
                }

                input = FileInputStream(sourceFile)
                output = FileOutputStream(destination.fileDescriptor)

                val buf = ByteArray(DEFAULT_BUFFER_SIZE)
                var bytesRead: Int
                while (input.read(buf).also { bytesRead = it } > 0) {
                    if (cancellationSignal?.isCanceled == true) {
                        callback.onWriteCancelled()
                        return
                    }
                    output.write(buf, 0, bytesRead)
                }
                output.flush()

                callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
            } catch (e: Exception) {
                callback.onWriteFailed(e.message ?: "Failed to write PDF for printing")
            } finally {
                runCatching { input?.close() }
                runCatching { output?.close() }
            }
        }
    }

    printManager.print(safeJobName, pda, null)
}
