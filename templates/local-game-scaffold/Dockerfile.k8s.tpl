FROM maven:3.9.9-eclipse-temurin-21 AS build
WORKDIR /workspace
COPY . .
RUN chmod +x ./mvnw && ./mvnw -q -DskipTests package \
    org.apache.maven.plugins:maven-dependency-plugin:3.7.1:copy-dependencies \
    -DincludeScope=runtime -DoutputDirectory=target/runtime-dependencies

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /workspace/target/classes ./classes
COPY --from=build /workspace/target/runtime-dependencies ./lib
USER 10001:10001
EXPOSE 9000/tcp
ENTRYPOINT ["java", "-cp", "/app/classes:/app/lib/*", "__PACKAGE__.__SERVER_CLASS__"]
