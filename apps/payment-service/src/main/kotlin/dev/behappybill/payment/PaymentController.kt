package dev.behappybill.payment

import org.slf4j.LoggerFactory
import org.springframework.http.HttpStatus
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.*
import java.time.Instant
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ThreadLocalRandom

data class PaymentRequest(val sessionId: String, val stationId: String, val energyWh: Long, val amountWon: Long)

data class Payment(
    val id: String,
    val sessionId: String,
    val stationId: String,
    val energyWh: Long,
    val amountWon: Long,
    val status: String,
    val approvedAt: Instant,
)

@RestController
class PaymentController(private val faults: Faults) {
    private val log = LoggerFactory.getLogger(javaClass)
    private val payments = ConcurrentHashMap<String, Payment>()

    @PostMapping("/payments")
    fun approve(@RequestBody req: PaymentRequest): ResponseEntity<Any> {
        // 카드사 승인 호출을 흉내 낸 기본 지연(20~60ms)과 주입된 지연
        Thread.sleep(ThreadLocalRandom.current().nextLong(20, 60) + faults.extraLatencyMs())

        if (faults.shouldFail()) {
            log.warn("payment declined by injected fault sessionId={} stationId={}", req.sessionId, req.stationId)
            return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE)
                .body(mapOf("error" to "PG_UNAVAILABLE", "sessionId" to req.sessionId))
        }

        val payment = Payment(
            id = UUID.randomUUID().toString(),
            sessionId = req.sessionId,
            stationId = req.stationId,
            energyWh = req.energyWh,
            amountWon = req.amountWon,
            status = "APPROVED",
            approvedAt = Instant.now(),
        )
        payments[payment.id] = payment
        log.info("payment approved paymentId={} sessionId={} amountWon={}", payment.id, req.sessionId, req.amountWon)
        return ResponseEntity.status(HttpStatus.CREATED).body(payment)
    }

    @GetMapping("/payments/{id}")
    fun get(@PathVariable id: String): ResponseEntity<Payment> =
        payments[id]?.let { ResponseEntity.ok(it) } ?: ResponseEntity.notFound().build()

    @GetMapping("/admin/faults")
    fun faults() = FaultSettings(faults.errorRate, faults.latencyMs, faults.latencyRate)

    @PutMapping("/admin/faults")
    fun setFaults(@RequestBody s: FaultSettings): FaultSettings {
        faults.errorRate = s.errorRate
        faults.latencyMs = s.latencyMs
        faults.latencyRate = s.latencyRate
        log.warn("fault settings changed errorRate={} latencyMs={} latencyRate={}", s.errorRate, s.latencyMs, s.latencyRate)
        return s
    }
}
