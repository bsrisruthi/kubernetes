package com.sap.cc.fortunecookies;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.web.servlet.MockMvc;

@SpringBootTest
@AutoConfigureMockMvc
public class FortuneCookieControllerTest {

	@Autowired
	private MockMvc mockMvc;

	@Test
	public void shouldReturnAnyQuote() throws Exception {

		final MockHttpServletResponse response = this.mockMvc.perform(get("/")).andReturn().getResponse();

		assertThat(response.getStatus()).withFailMessage("Expected HTTP response status " + HttpStatus.OK
				+ " for GET request to the FortuneCookieController getQuote() endpoint, but it was: "
				+ response.getStatus()).isEqualTo(HttpStatus.OK.value());

		assertThat(response.getContentType())
				.withFailMessage("Expected response content type " + MediaType.TEXT_PLAIN_VALUE
						+ " for GET request to the FortuneCookieController getQuote() endpoint, but it was: "
						+ response.getContentType())
				.contains(MediaType.TEXT_PLAIN_VALUE);

		assertThat(response.getContentAsString())
				.withFailMessage("Expected response content to contain an actual quote").isNotEmpty();
	}

}
