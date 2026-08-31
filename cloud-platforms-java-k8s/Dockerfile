FROM --platform=linux/amd64 maven:sapmachine AS builder
COPY . /app
WORKDIR /app
RUN mvn verify


FROM --platform=linux/amd64 sapmachine:lts
COPY --from=builder /app/target/fortune-cookies.jar /app/fortune-cookies.jar
EXPOSE 8080

CMD ["java", "-jar", "/app/fortune-cookies.jar"]