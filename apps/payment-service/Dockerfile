FROM eclipse-temurin:21-jdk AS build
WORKDIR /src
COPY gradlew settings.gradle.kts build.gradle.kts ./
COPY gradle ./gradle
RUN chmod +x gradlew
RUN ./gradlew --no-daemon dependencies > /dev/null
COPY src ./src
RUN ./gradlew --no-daemon bootJar -x test

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /src/build/libs/payment-service-0.1.0.jar app.jar
EXPOSE 8080
# 에이전트를 이미지에 넣지 않는다. OTel Operator가 파드를 만들 때 JAVA_TOOL_OPTIONS로 주입한다.
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
