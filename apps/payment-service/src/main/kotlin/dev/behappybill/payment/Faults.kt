package dev.behappybill.payment

import org.springframework.beans.factory.annotation.Value
import org.springframework.stereotype.Component
import java.util.concurrent.ThreadLocalRandom

/**
 * 장애 주입 설정. SLO 알림과 대시보드를 시연하려고 일부러 지연과 에러를 넣는다.
 * 환경 변수로 기본값을 주고, /admin/faults 로 실행 중에 바꿀 수 있다.
 */
@Component
class Faults(
    @Value("\${FAULT_ERROR_RATE:0.0}") @Volatile var errorRate: Double,
    @Value("\${FAULT_LATENCY_MS:0}") @Volatile var latencyMs: Long,
    @Value("\${FAULT_LATENCY_RATE:0.0}") @Volatile var latencyRate: Double,
) {
    fun shouldFail(): Boolean = ThreadLocalRandom.current().nextDouble() < errorRate

    fun extraLatencyMs(): Long =
        if (latencyMs > 0 && ThreadLocalRandom.current().nextDouble() < latencyRate) latencyMs else 0
}

data class FaultSettings(val errorRate: Double, val latencyMs: Long, val latencyRate: Double)
